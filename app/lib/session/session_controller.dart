import 'dart:async';

import 'package:acp/acp.dart';
import 'package:flutter/foundation.dart';

import '../agents/agent_connection.dart';
import '../agents/agent_profile.dart';
import '../infra/log_buffer.dart';
import '../infra/process_runner.dart';
import 'agent_state_event.dart';
import 'session_reducer.dart';
import 'transcript_models.dart';

/// Factory hook for establishing an [AgentConnection] (injectable for tests).
typedef AgentConnectionFactory = Future<AgentConnection> Function({
  required AgentProfile profile,
  required String workingDirectory,
  String? executableOverride,
  PermissionRequestHandler? onPermissionRequest,
});

/// Controls a single live ACP conversation session.
final class SessionController extends ChangeNotifier {
  SessionController({
    required String id,
    required this.profile,
    required String workspacePath,
    required this._eventBus,
    required this._connectAgent,
    this.executableOverride,
    this.autoCancelPermissions = false,
    this.preferredModelId,
    this.preferredThoughtLevel,
    this.preferredModeId,
    this.onPermissionRequested,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _state = SessionSnapshot(
         id: id,
         agentProfileId: profile.id,
         workspacePath: workspacePath,
       );

  final AgentProfile profile;
  final String? executableOverride;
  final bool autoCancelPermissions;
  final String? preferredModelId;
  final String? preferredThoughtLevel;
  final String? preferredModeId;
  final ValueChanged<PermissionRequest>? onPermissionRequested;
  final AgentStateEventBus _eventBus;
  final AgentConnectionFactory _connectAgent;
  final DateTime Function() _clock;

  SessionSnapshot _state;
  AgentConnection? _connection;
  StreamSubscription<SessionUpdateEvent>? _updateSub;
  Completer<PermissionOutcome>? _permissionCompleter;
  int _entryCounter = 0;
  bool _disposed = false;

  /// Current immutable snapshot of this session.
  SessionSnapshot get state => _state;

  /// Underlying live connection, if established.
  AgentConnection? get connection => _connection;

  String _nextEntryId() => '${_state.id}-entry-${++_entryCounter}';

  /// Launches the agent (if not yet connected) and calls `session/new`.
  Future<void> connect() async {
    if (_disposed) return;
    if (_connection != null && _connection!.isConnected && _state.isConnected) {
      return;
    }

    _updateState(
      _state.copyWith(status: SessionStatus.connecting, clearError: true),
    );

    try {
      final conn = await _connectAgent(
        profile: profile,
        workingDirectory: _state.workspacePath,
        executableOverride: executableOverride,
        onPermissionRequest: _handlePermissionRequest,
      );
      if (_disposed) {
        await conn.disconnect();
        return;
      }

      _connection = conn;
      final created = await conn.client.newSession(cwd: _state.workspacePath);
      if (_disposed) {
        await conn.disconnect();
        return;
      }

      _updateSub = conn.client.updates.listen((event) {
        if (event.sessionId != _state.acpSessionId) return;
        final reduced = SessionReducer.reduceUpdate(
          _state,
          event.update,
          now: _clock(),
          nextEntryId: _nextEntryId,
        );
        _applyReduceResult(reduced);
      });

      _applyReduceResult(SessionReducer.applySessionCreated(_state, created));
      await _applyPreferredDefaults();
    } catch (error) {
      final classified = AgentConnection.classifyError(error, profile);
      _applyReduceResult(
        SessionReducer.fail(_state, error: classified, now: _clock()),
        errorDetail: classified.message,
      );
      rethrow;
    }
  }

  /// Sends a user text prompt, connecting first if necessary.
  Future<void> sendPrompt(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _disposed) return;

    if (!_state.isConnected ||
        _connection == null ||
        !_connection!.isConnected) {
      await connect();
    }
    final conn = _connection;
    final acpSessionId = _state.acpSessionId;
    if (conn == null || acpSessionId == null || _disposed) return;

    _applyReduceResult(
      SessionReducer.startPrompt(
        _state,
        text: trimmed,
        entryId: _nextEntryId(),
        now: _clock(),
      ),
    );

    try {
      final result = await conn.client.prompt(
        sessionId: acpSessionId,
        prompt: [TextContent(trimmed)],
      );
      if (_disposed) return;
      _applyReduceResult(
        SessionReducer.finishPrompt(_state, result: result, now: _clock()),
      );
    } catch (error) {
      if (_disposed) return;
      final classified = AgentConnection.classifyError(error, profile);
      _applyReduceResult(
        SessionReducer.fail(_state, error: classified, now: _clock()),
        errorDetail: classified.message,
      );
    }
  }

  /// Cancels the currently running turn via `session/cancel`.
  void cancelTurn() {
    final conn = _connection;
    final acpSessionId = _state.acpSessionId;
    if (conn == null || acpSessionId == null || !_state.isBusy) return;

    // Also dismiss any pending permission wait so the agent can abort cleanly.
    if (_permissionCompleter != null && !_permissionCompleter!.isCompleted) {
      _permissionCompleter!.complete(const PermissionCancelled());
      _permissionCompleter = null;
    }

    conn.client.cancel(sessionId: acpSessionId);
  }

  /// Updates an ACP session configuration option (`model`, `thought_level`, `mode`).
  Future<void> setConfigOption(String configId, String value) async {
    final conn = _connection;
    final acpSessionId = _state.acpSessionId;
    if (conn == null || acpSessionId == null || _disposed) return;

    try {
      final result = await conn.client.setConfigOption(
        sessionId: acpSessionId,
        configId: configId,
        value: value,
      );
      if (_disposed) return;
      if (result.configOptions.isNotEmpty) {
        var nextState = _state.copyWith(configOptions: result.configOptions);
        final modeOpt = nextState.modeConfigOption;
        if (modeOpt != null && nextState.modes != null) {
          nextState = nextState.copyWith(
            modes: nextState.modes!.copyWith(
              currentModeId: modeOpt.currentValue,
            ),
          );
        }
        _updateState(nextState);
      }
    } catch (error) {
      debugPrint('SessionController.setConfigOption($configId=$value) failed: $error');
    }
  }

  /// Switches the active model, preferring `session/set_config_option` and
  /// falling back to `session/set_model` for agents without configOptions.
  Future<void> selectModel(String modelId) async {
    final conn = _connection;
    final acpSessionId = _state.acpSessionId;
    if (conn == null || acpSessionId == null || _disposed) return;

    final modelOption = _state.modelConfigOption;
    if (modelOption != null &&
        modelOption.options.any((choice) => choice.value == modelId)) {
      await setConfigOption(modelOption.id, modelId);
      return;
    }

    try {
      await conn.client.setModel(sessionId: acpSessionId, modelId: modelId);
      if (_disposed) return;
      if (_state.models != null) {
        _updateState(
          _state.copyWith(
            models: _state.models!.copyWith(currentModelId: modelId),
          ),
        );
      }
    } catch (error) {
      debugPrint('SessionController.selectModel($modelId) failed: $error');
    }
  }

  /// Switches the active model's thinking effort (`low`, `medium`, `high`, `xhigh`, ...).
  Future<void> selectThoughtLevel(String level) async {
    final thoughtOption = _state.thoughtLevelConfigOption;
    if (thoughtOption == null || _disposed) return;
    if (!thoughtOption.options.any((choice) => choice.value == level)) return;
    await setConfigOption(thoughtOption.id, level);
  }

  /// Switches the active execution mode (`default`, `accept-edits`, `auto`, `plan`, ...).
  Future<void> selectMode(String modeId) async {
    final conn = _connection;
    final acpSessionId = _state.acpSessionId;
    if (conn == null || acpSessionId == null || _disposed) return;

    final modeOption = _state.modeConfigOption;
    if (modeOption != null &&
        modeOption.options.any((choice) => choice.value == modeId)) {
      await setConfigOption(modeOption.id, modeId);
      return;
    }

    try {
      await conn.client.setMode(sessionId: acpSessionId, modeId: modeId);
      if (_disposed) return;
      _applyReduceResult(
        SessionReducer.reduceUpdate(
          _state,
          CurrentModeUpdate(currentModeId: modeId),
          now: _clock(),
          nextEntryId: _nextEntryId,
        ),
      );
    } catch (error) {
      debugPrint('SessionController.selectMode($modeId) failed: $error');
    }
  }

  Future<void> _applyPreferredDefaults() async {
    final prefModel = preferredModelId;
    if (prefModel != null && prefModel.isNotEmpty) {
      final modelOpt = _state.modelConfigOption;
      if (modelOpt != null &&
          modelOpt.currentValue != prefModel &&
          modelOpt.options.any((o) => o.value == prefModel)) {
        await selectModel(prefModel);
      }
    }
    final prefThought = preferredThoughtLevel;
    if (prefThought != null && prefThought.isNotEmpty) {
      final thoughtOpt = _state.thoughtLevelConfigOption;
      if (thoughtOpt != null &&
          thoughtOpt.currentValue != prefThought &&
          thoughtOpt.options.any((o) => o.value == prefThought)) {
        await selectThoughtLevel(prefThought);
      }
    }
    final prefMode = preferredModeId;
    if (prefMode != null && prefMode.isNotEmpty) {
      final modeOpt = _state.modeConfigOption;
      if (modeOpt != null &&
          modeOpt.currentValue != prefMode &&
          modeOpt.options.any((o) => o.value == prefMode)) {
        await selectMode(prefMode);
      }
    }
  }

  /// Resolves an active `session/request_permission` prompt.
  void respondToPermission(PermissionOutcome outcome) {
    final completer = _permissionCompleter;
    if (completer == null || completer.isCompleted) return;
    _permissionCompleter = null;
    _applyReduceResult(SessionReducer.clearPendingPermission(_state));
    completer.complete(outcome);
  }

  Future<PermissionOutcome> _handlePermissionRequest(
    PermissionRequest request,
  ) async {
    if (_disposed || autoCancelPermissions) {
      return const PermissionCancelled();
    }
    final completer = Completer<PermissionOutcome>();
    _permissionCompleter = completer;
    _applyReduceResult(
      SessionReducer.setPendingPermission(
        _state,
        request: request,
        now: _clock(),
      ),
      errorDetail: request.title,
    );
    onPermissionRequested?.call(request);
    return completer.future;
  }

  void _applyReduceResult(SessionReduceResult result, {String? errorDetail}) {
    _updateState(result.state);
    final transition = result.activityTransition;
    if (transition != null) {
      _eventBus.publish(
        AgentStateEvent(
          sessionId: _state.id,
          agentId: profile.id,
          state: transition,
          timestamp: _clock(),
          detail: errorDetail,
        ),
      );
    }
  }

  void _updateState(SessionSnapshot next) {
    _state = next;
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Disconnects the agent process and cleans up subscriptions.
  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    if (_permissionCompleter != null && !_permissionCompleter!.isCompleted) {
      _permissionCompleter!.complete(const PermissionCancelled());
      _permissionCompleter = null;
    }
    await _updateSub?.cancel();
    _updateSub = null;
    final conn = _connection;
    _connection = null;
    if (conn != null) {
      await conn.disconnect();
    }
    _eventBus.removeSession(_state.id);
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

/// Manages active [SessionController] instances across workspaces.
final class SessionManager extends ChangeNotifier {
  SessionManager({
    required this.processRunner,
    required this.eventBus,
    this.logBuffer,
    AgentConnectionFactory? connectionFactory,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _connectionFactory =
           connectionFactory ??
           (({
             required profile,
             required workingDirectory,
             executableOverride,
             onPermissionRequest,
           }) => AgentConnection.connect(
             profile: profile,
             processRunner: processRunner,
             workingDirectory: workingDirectory,
             executableOverride: executableOverride,
             logBuffer: logBuffer,
             onPermissionRequest: onPermissionRequest,
           ));

  final ProcessRunner processRunner;
  final AgentStateEventBus eventBus;
  final LogBuffer? logBuffer;
  final AgentConnectionFactory _connectionFactory;
  final DateTime Function() _clock;

  final List<SessionController> _sessions = <SessionController>[];
  String? _activeSessionId;
  int _sessionCounter = 0;

  /// All currently open sessions.
  List<SessionController> get sessions =>
      List<SessionController>.unmodifiable(_sessions);

  /// Currently selected session ID, or `null` in empty state.
  String? get activeSessionId => _activeSessionId;

  /// Currently active [SessionController], if any.
  SessionController? get activeSession {
    final id = _activeSessionId;
    if (id == null) return null;
    for (final session in _sessions) {
      if (session.state.id == id) return session;
    }
    return null;
  }

  /// Creates and selects a new session for [profile] in [workspacePath].
  SessionController createSession({
    required AgentProfile profile,
    required String workspacePath,
    String? executableOverride,
    bool autoCancelPermissions = false,
    String? preferredModelId,
    String? preferredThoughtLevel,
    String? preferredModeId,
    ValueChanged<PermissionRequest>? onPermissionRequested,
  }) {
    final id = 'session-${++_sessionCounter}';
    final controller = SessionController(
      id: id,
      profile: profile,
      workspacePath: workspacePath,
      eventBus: eventBus,
      connectAgent: _connectionFactory,
      executableOverride: executableOverride,
      autoCancelPermissions: autoCancelPermissions,
      preferredModelId: preferredModelId,
      preferredThoughtLevel: preferredThoughtLevel,
      preferredModeId: preferredModeId,
      onPermissionRequested: onPermissionRequested,
      clock: _clock,
    );
    _sessions.insert(0, controller);
    _activeSessionId = id;
    notifyListeners();
    return controller;
  }

  /// Switches the active session by [sessionId].
  void selectSession(String? sessionId) {
    if (_activeSessionId == sessionId) return;
    _activeSessionId = sessionId;
    notifyListeners();
  }

  /// Closes and removes a session by [sessionId].
  Future<void> closeSession(String sessionId) async {
    final index = _sessions.indexWhere((s) => s.state.id == sessionId);
    if (index < 0) return;
    final removed = _sessions.removeAt(index);
    if (_activeSessionId == sessionId) {
      _activeSessionId = _sessions.isNotEmpty ? _sessions.first.state.id : null;
    }
    notifyListeners();
    await removed.close();
  }

  /// Closes all open sessions cleanly.
  Future<void> closeAll() async {
    final toClose = List<SessionController>.of(_sessions);
    _sessions.clear();
    _activeSessionId = null;
    notifyListeners();
    for (final session in toClose) {
      await session.close();
    }
  }

  @override
  void dispose() {
    unawaited(closeAll());
    super.dispose();
  }
}
