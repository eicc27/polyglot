import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp/acp.dart';
import 'package:flutter/foundation.dart';

import '../infra/log_buffer.dart';
import '../infra/process_runner.dart';
import '../services/acpd_ffi_service.dart';
import 'agent_profile.dart';

/// Lifecycle state of an [AgentConnection].
enum AgentConnectionStatus { disconnected, connecting, connected, error }

/// User-facing diagnostic error produced when launching or calling an agent.
final class AgentError {
  const AgentError({
    required this.message,
    this.isAuthError = false,
    this.isUnexpectedExit = false,
    this.exitCode,
    this.fixHint,
    this.cause,
  });

  final String message;
  final bool isAuthError;
  final bool isUnexpectedExit;
  final int? exitCode;
  final String? fixHint;
  final Object? cause;

  @override
  String toString() => fixHint != null ? '$message ($fixHint)' : message;
}

/// Exception carrying a classified [AgentError].
final class AgentConnectionException implements Exception {
  const AgentConnectionException(this.error);

  final AgentError error;

  @override
  String toString() => 'AgentConnectionException: $error';
}

/// Manages a running ACP agent child process and its [AcpClient] session.
final class AgentConnection extends ChangeNotifier {
  AgentConnection._({
    required this.profile,
    required this.resolvedExecutable,
    required this._process,
    required this._ffiConnection,
    required this.client,
    required this.initializeResult,
    required this._logBuffer,
    required this._stderrSub,
    required this._wireSub,
    required this._protoErrSub,
  }) : _status = AgentConnectionStatus.connected {
    final exitFuture = _ffiConnection?.exitCode ?? _process!.exitCode;
    unawaited(
      exitFuture.then((code) {
        _exitCode = code;
        if (_disposed) return;
        _logBuffer?.add(
          LogSource.app,
          'Agent process exited with code $code.',
          tag: profile.id,
        );
        if (_status == AgentConnectionStatus.connected &&
            !_intentionalDisconnect) {
          _status = code == 0
              ? AgentConnectionStatus.disconnected
              : AgentConnectionStatus.error;
          _lastError = AgentError(
            message: '${profile.name} exited unexpectedly (code $code).',
            isUnexpectedExit: true,
            exitCode: code,
            fixHint:
                'Reconnect to resume via 3-tier session recovery, or copy redacted diagnostics.',
          );
          if (!_unexpectedExitController.isClosed) {
            _unexpectedExitController.add(code);
          }
          notifyListeners();
        }
      }),
    );
  }

  /// Launches [profile], performs ACP `initialize`, and returns a connected handle.
  ///
  /// When [acpdRuntime] is supplied (or [useRustFfi] is `true` on real
  /// [IoProcessRunner] launches and `acpd_ffi` is loaded), the agent subprocess
  /// and NDJSON JSON-RPC 2.0 transport run inside Rust `polyglot-acpd` FFI
  /// (Win32 Job Objects / Unix process groups + bounded Tokio streaming).
  /// Falls back cleanly to [processRunner] when running with injected test mocks
  /// or when the native `acpd_ffi` library is unavailable.
  static Future<AgentConnection> connect({
    required AgentProfile profile,
    required ProcessRunner processRunner,
    String? executableOverride,
    String? workingDirectory,
    LogBuffer? logBuffer,
    PermissionRequestHandler? onPermissionRequest,
    ElicitationRequestHandler? onElicitationRequest,
    ValueChanged<String>? onStderrLine,
    AcpdFfiRuntime? acpdRuntime,
    bool useRustFfi = true,
    ClientInfo clientInfo = const ClientInfo(
      name: 'polyglot',
      version: '0.1.0',
      title: 'Polyglot',
    ),
    Duration initializeTimeout = const Duration(seconds: 20),
  }) async {
    final override = executableOverride?.trim();
    final command = (override != null && override.isNotEmpty)
        ? override
        : profile.command;

    final effectiveFfiRuntime =
        acpdRuntime ??
        (useRustFfi && processRunner is IoProcessRunner
            ? AcpdFfiService.trySharedRuntime()
            : null);

    if (effectiveFfiRuntime != null && !effectiveFfiRuntime.isDisposed) {
      final transport = _openRustFfiTransport(
        runtime: effectiveFfiRuntime,
        profile: profile,
        command: command,
        workingDirectory: workingDirectory,
        logBuffer: logBuffer,
      );
      return _initializeAndWrap(
        transport: transport,
        profile: profile,
        logBuffer: logBuffer,
        onPermissionRequest: onPermissionRequest,
        onElicitationRequest: onElicitationRequest,
        onStderrLine: onStderrLine,
        clientInfo: clientInfo,
        initializeTimeout: initializeTimeout,
      );
    }

    final transport = await _openFallbackProcessTransport(
      processRunner: processRunner,
      profile: profile,
      command: command,
      workingDirectory: workingDirectory,
      logBuffer: logBuffer,
    );
    return _initializeAndWrap(
      transport: transport,
      profile: profile,
      logBuffer: logBuffer,
      onPermissionRequest: onPermissionRequest,
      onElicitationRequest: onElicitationRequest,
      onStderrLine: onStderrLine,
      clientInfo: clientInfo,
      initializeTimeout: initializeTimeout,
    );
  }

  static Map<String, Object?> _buildClientInitMeta(AgentProfile profile) =>
      <String, Object?>{
        'terminal_output': true,
        'terminal_output_delta': true,
        if (profile.providerKind == AgentProviderKind.codex)
          'jetbrains': const <String, Object?>{'air': <String, Object?>{}},
      };

  static _OpenedAgentTransport _openRustFfiTransport({
    required AcpdFfiRuntime runtime,
    required AgentProfile profile,
    required String command,
    required String? workingDirectory,
    required LogBuffer? logBuffer,
  }) {
    final mergedEnv = <String, String>{
      ...DesktopShellEnvironment.effectiveEnvironment,
      ...profile.env,
    };
    final AcpdFfiConnection ffiConn;
    try {
      ffiConn = runtime.spawnConnection(
        command: command,
        args: profile.args,
        workingDirectory: workingDirectory,
        environment: mergedEnv,
        fallbackSearchPaths: profile.fallbackSearchPaths,
      );
    } on AcpdFfiException catch (error) {
      if (error.notFound) {
        throw AgentConnectionException(
          AgentError(
            message: '${profile.name} executable "$command" was not found.',
            fixHint:
                'Install ${profile.name} or configure the agent executable path in Settings.',
            cause: error,
          ),
        );
      }
      throw AgentConnectionException(classifyError(error, profile));
    }

    logBuffer?.add(
      LogSource.app,
      'Starting ${profile.name} via Rust acpd-ffi (pid=${ffiConn.pid}): '
      '${ffiConn.resolvedExecutable} ${profile.args.join(' ')}',
      tag: profile.id,
    );

    return _OpenedAgentTransport(
      resolvedExecutable: ffiConn.resolvedExecutable,
      peer: ffiConn.peer,
      stderrLines: ffiConn.stderrLines,
      ffiConnection: ffiConn,
      process: null,
      transportLabel: 'Rust acpd-ffi',
    );
  }

  /// Thin fallback transport used for injected mock [ProcessRunner] tests and
  /// environments where the native `acpd_ffi` shared library is absent.
  static Future<_OpenedAgentTransport> _openFallbackProcessTransport({
    required ProcessRunner processRunner,
    required AgentProfile profile,
    required String command,
    required String? workingDirectory,
    required LogBuffer? logBuffer,
  }) async {
    final resolved = await processRunner.findExecutable(
      command,
      extraSearchPaths: profile.fallbackSearchPaths,
    );
    if (resolved == null) {
      throw AgentConnectionException(
        AgentError(
          message: '${profile.name} executable "$command" was not found.',
          fixHint:
              'Install ${profile.name} or configure the agent executable path in Settings.',
        ),
      );
    }

    logBuffer?.add(
      LogSource.app,
      'Starting ${profile.name}: $resolved ${profile.args.join(' ')}',
      tag: profile.id,
    );

    final ManagedProcess process;
    try {
      process = await processRunner.start(
        resolved,
        profile.args,
        workingDirectory: workingDirectory,
        environment: profile.env.isEmpty ? null : profile.env,
      );
    } catch (error) {
      throw AgentConnectionException(classifyError(error, profile));
    }

    return _OpenedAgentTransport(
      resolvedExecutable: resolved,
      peer: JsonRpcPeer.fromByteStreams(
        incomingBytes: process.stdout,
        outgoingSink: process.stdin,
      ),
      stderrLines: process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter()),
      ffiConnection: null,
      process: process,
      transportLabel: null,
    );
  }

  static Future<AgentConnection> _initializeAndWrap({
    required _OpenedAgentTransport transport,
    required AgentProfile profile,
    required LogBuffer? logBuffer,
    required PermissionRequestHandler? onPermissionRequest,
    required ElicitationRequestHandler? onElicitationRequest,
    required ValueChanged<String>? onStderrLine,
    required ClientInfo clientInfo,
    required Duration initializeTimeout,
  }) async {
    final client = AcpClient(
      peer: transport.peer,
      onPermissionRequest: onPermissionRequest,
      onElicitationRequest: onElicitationRequest,
    );

    // Subscribe once before initialize so startup errors and wire frames are logged.
    final startupStderr = <String>[];
    var initializing = true;
    final stderrSub = transport.stderrLines.listen((line) {
      if (initializing && startupStderr.length < 10) {
        startupStderr.add(line);
      }
      logBuffer?.add(LogSource.stderr, line, tag: profile.id);
      onStderrLine?.call(line);
    });
    final wireSub = client.wireLogs.listen((entry) {
      logBuffer?.add(
        entry.direction == AcpWireDirection.incoming
            ? LogSource.acpIn
            : LogSource.acpOut,
        entry.rawLine,
        tag: profile.id,
        timestamp: entry.timestamp,
      );
    });
    final protoErrSub = client.protocolErrors.listen((err) {
      logBuffer?.add(LogSource.app, err.message, tag: profile.id);
    });

    try {
      final clientMeta = _buildClientInitMeta(profile);
      final initResult = await client
          .initialize(
            clientInfo: clientInfo,
            clientCapabilities: ClientCapabilities(
              elicitation: const ElicitationCapabilities(form: true, url: true),
              meta: clientMeta,
            ),
          )
          .timeout(initializeTimeout);

      initializing = false;
      final transportSuffix = transport.transportLabel != null
          ? ', ${transport.transportLabel}'
          : '';
      logBuffer?.add(
        LogSource.app,
        'Connected to ${initResult.agentInfo?.name ?? profile.name} '
                '${initResult.agentInfo?.version ?? ''} '
                '(ACP v${initResult.protocolVersion}$transportSuffix).'
            .trim(),
        tag: profile.id,
      );

      return AgentConnection._(
        profile: profile,
        resolvedExecutable: transport.resolvedExecutable,
        process: transport.process,
        ffiConnection: transport.ffiConnection,
        client: client,
        initializeResult: initResult,
        logBuffer: logBuffer,
        stderrSub: stderrSub,
        wireSub: wireSub,
        protoErrSub: protoErrSub,
      );
    } catch (error) {
      initializing = false;
      await stderrSub.cancel();
      await wireSub.cancel();
      await protoErrSub.cancel();
      await client.close();
      if (transport.ffiConnection != null) {
        await transport.ffiConnection!.close();
      } else {
        transport.process?.kill();
      }
      final classified = classifyError(
        error,
        profile,
        stderrTail: startupStderr.join('\n'),
      );
      logBuffer?.add(
        LogSource.app,
        'Connect failed: $classified',
        tag: profile.id,
      );
      throw AgentConnectionException(classified);
    }
  }

  /// Classifies transport, process, or ACP RPC failures into actionable errors.
  static AgentError classifyError(
    Object error,
    AgentProfile profile, {
    String? stderrTail,
  }) {
    if (error is AgentConnectionException) return error.error;

    final loginCmd = profile.loginCommandHint ?? profile.command;
    if (error is AcpRpcException) {
      if (error.isAuthRequired) {
        return AgentError(
          message:
              '${profile.name} requires authentication: ${error.error.message}',
          isAuthError: true,
          fixHint: 'Run "$loginCmd" in a terminal to sign in, then retry.',
          cause: error,
        );
      }
      return AgentError(
        message: '${profile.name} returned an error: ${error.error.message}',
        fixHint: 'Open the Log tab for full protocol details.',
        cause: error,
      );
    }

    if (error is TimeoutException) {
      return AgentError(
        message: '${profile.name} did not respond in time.',
        fixHint: 'Check your network connection and the Log tab, then retry.',
        cause: error,
      );
    }

    if (error is ProcessException) {
      return AgentError(
        message: 'Failed to launch ${profile.name}: ${error.message}',
        fixHint: 'Verify the executable path in Settings.',
        cause: error,
      );
    }

    final detail = stderrTail != null && stderrTail.trim().isNotEmpty
        ? ' (${stderrTail.trim()})'
        : '';
    return AgentError(
      message: '${profile.name} connection failed: $error$detail',
      fixHint: 'Check the Log tab for details.',
      cause: error,
    );
  }

  final AgentProfile profile;
  final String resolvedExecutable;
  final ManagedProcess? _process;
  final AcpdFfiConnection? _ffiConnection;
  final AcpClient client;
  final InitializeResult initializeResult;
  final LogBuffer? _logBuffer;

  /// Whether this connection is backed by the native Rust `polyglot-acpd` FFI engine.
  bool get isRustFfiBacked => _ffiConnection != null;

  final StreamSubscription<String> _stderrSub;
  final StreamSubscription<AcpWireLogEntry> _wireSub;
  final StreamSubscription<AcpTransportException> _protoErrSub;

  final StreamController<int> _unexpectedExitController =
      StreamController<int>.broadcast();

  AgentConnectionStatus _status;
  AgentError? _lastError;
  int? _exitCode;
  bool _disposed = false;
  bool _intentionalDisconnect = false;

  /// Emits the process exit code whenever the child agent exits unexpectedly
  /// while still connected (never fires on intentional [disconnect]).
  Stream<int> get onUnexpectedExit => _unexpectedExitController.stream;

  AgentConnectionStatus get status => _status;
  AgentError? get lastError => _lastError;
  int? get exitCode => _exitCode;
  AgentCapabilities get capabilities => initializeResult.agentCapabilities;
  AgentInfo? get agentInfo => initializeResult.agentInfo;
  List<AuthMethod> get authMethods => initializeResult.authMethods;
  bool get isConnected =>
      _status == AgentConnectionStatus.connected && !_disposed;

  /// Shuts down the ACP client and terminates the child agent process.
  Future<void> disconnect() async {
    if (_disposed) return;
    _intentionalDisconnect = true;
    _disposed = true;
    _status = AgentConnectionStatus.disconnected;
    await _stderrSub.cancel();
    await _wireSub.cancel();
    await _protoErrSub.cancel();
    await client.close();
    if (!_unexpectedExitController.isClosed) {
      await _unexpectedExitController.close();
    }
    if (_ffiConnection != null) {
      await _ffiConnection.close();
    } else if (_process != null) {
      try {
        await _process.exitCode.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        _process.kill();
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    if (!_disposed) {
      unawaited(disconnect());
    }
    super.dispose();
  }
}

final class _OpenedAgentTransport {
  const _OpenedAgentTransport({
    required this.resolvedExecutable,
    required this.peer,
    required this.stderrLines,
    required this.ffiConnection,
    required this.process,
    required this.transportLabel,
  });

  final String resolvedExecutable;
  final AcpJsonRpcPeer peer;
  final Stream<String> stderrLines;
  final AcpdFfiConnection? ffiConnection;
  final ManagedProcess? process;
  final String? transportLabel;
}
