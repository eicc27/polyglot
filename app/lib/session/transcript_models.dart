import 'package:acp/acp.dart';

import '../agents/agent_connection.dart';
import 'agent_state_event.dart';

/// High-level lifecycle status of a chat session.
enum SessionStatus { idle, connecting, running, needsPermission, error }

/// Immutable document-style transcript item rendered in the session view.
sealed class TranscriptEntry {
  const TranscriptEntry({required this.id, required this.timestamp});

  final String id;
  final DateTime timestamp;
}

/// Prompt submitted by the user.
final class UserPromptEntry extends TranscriptEntry {
  const UserPromptEntry({
    required super.id,
    required super.timestamp,
    required this.text,
  });

  final String text;
}

/// Collapsible reasoning block (`Thought for Ns`).
final class ThoughtEntry extends TranscriptEntry {
  const ThoughtEntry({
    required super.id,
    required super.timestamp,
    required this.text,
    required this.startedAt,
    this.completedAt,
  });

  final String text;
  final DateTime startedAt;
  final DateTime? completedAt;

  bool get isCompleted => completedAt != null;

  /// Elapsed thinking duration, frozen at [completedAt] once complete.
  Duration durationAt(DateTime now) {
    final end = completedAt ?? now;
    final diff = end.difference(startedAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  ThoughtEntry copyWith({String? text, DateTime? completedAt}) => ThoughtEntry(
    id: id,
    timestamp: timestamp,
    text: text ?? this.text,
    startedAt: startedAt,
    completedAt: completedAt ?? this.completedAt,
  );
}

/// Streamed or finalized markdown response from the agent.
final class AssistantMessageEntry extends TranscriptEntry {
  const AssistantMessageEntry({
    required super.id,
    required super.timestamp,
    required this.text,
    required this.isStreaming,
    this.messageId,
  });

  final String text;
  final bool isStreaming;
  final String? messageId;

  AssistantMessageEntry copyWith({String? text, bool? isStreaming}) =>
      AssistantMessageEntry(
        id: id,
        timestamp: timestamp,
        text: text ?? this.text,
        isStreaming: isStreaming ?? this.isStreaming,
        messageId: messageId,
      );
}

/// Tool invocation row tracked in the transcript (expanded UI in M2).
final class ToolCallEntry extends TranscriptEntry {
  const ToolCallEntry({
    required super.id,
    required super.timestamp,
    required this.toolCallId,
    required this.title,
    required this.status,
    this.kind,
    this.locations = const [],
    this.content = const [],
    this.rawInput,
    this.rawOutput,
  });

  final String toolCallId;
  final String title;
  final String? kind;
  final ToolCallStatus status;
  final List<ToolCallLocation> locations;
  final List<ToolCallContent> content;
  final Object? rawInput;
  final Object? rawOutput;

  ToolCallEntry copyWith({
    String? title,
    String? kind,
    ToolCallStatus? status,
    List<ToolCallLocation>? locations,
    List<ToolCallContent>? content,
    Object? rawInput,
    bool updateRawInput = false,
    Object? rawOutput,
    bool updateRawOutput = false,
  }) => ToolCallEntry(
    id: id,
    timestamp: timestamp,
    toolCallId: toolCallId,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    status: status ?? this.status,
    locations: locations ?? this.locations,
    content: content ?? this.content,
    rawInput: updateRawInput ? rawInput : this.rawInput,
    rawOutput: updateRawOutput ? rawOutput : this.rawOutput,
  );
}

/// Pending permission request awaiting user approval/rejection.
final class PendingPermission {
  const PendingPermission({required this.request, required this.receivedAt});

  final PermissionRequest request;
  final DateTime receivedAt;
}

/// Context window and token usage metrics for a session.
final class SessionUsage {
  const SessionUsage({
    this.contextUsed = 0,
    this.contextSize = 0,
    this.lastTurnUsage,
  });

  final int contextUsed;
  final int contextSize;
  final TokenUsage? lastTurnUsage;

  SessionUsage copyWith({
    int? contextUsed,
    int? contextSize,
    TokenUsage? lastTurnUsage,
  }) => SessionUsage(
    contextUsed: contextUsed ?? this.contextUsed,
    contextSize: contextSize ?? this.contextSize,
    lastTurnUsage: lastTurnUsage ?? this.lastTurnUsage,
  );
}

/// Complete immutable snapshot of one Polyglot session.
final class SessionSnapshot {
  const SessionSnapshot({
    required this.id,
    required this.agentProfileId,
    required this.workspacePath,
    this.acpSessionId,
    this.title,
    this.status = SessionStatus.idle,
    this.activityState = AgentActivityState.idle,
    this.entries = const [],
    this.models,
    this.modes,
    this.configOptions = const [],
    this.availableCommands = const [],
    this.plan = const [],
    this.usage = const SessionUsage(),
    this.pendingPermission,
    this.lastStopReason,
    this.error,
  });

  final String id;
  final String agentProfileId;
  final String workspacePath;
  final String? acpSessionId;
  final String? title;
  final SessionStatus status;
  final AgentActivityState activityState;
  final List<TranscriptEntry> entries;
  final SessionModels? models;
  final SessionModes? modes;
  final List<ConfigOption> configOptions;
  final List<AvailableCommand> availableCommands;
  final List<PlanEntry> plan;
  final SessionUsage usage;
  final PendingPermission? pendingPermission;
  final StopReason? lastStopReason;
  final AgentError? error;

  bool get isConnected => acpSessionId != null;
  bool get isBusy =>
      status == SessionStatus.connecting ||
      status == SessionStatus.running ||
      status == SessionStatus.needsPermission;

  /// Returns the modern ACP `model` config option if offered by the agent.
  ConfigOption? get modelConfigOption => _findConfigOption('model');

  /// Returns the modern ACP `thought_level` config option if offered.
  ConfigOption? get thoughtLevelConfigOption =>
      _findConfigOption('thought_level');

  /// Returns the modern ACP `mode` config option if offered.
  ConfigOption? get modeConfigOption => _findConfigOption('mode');

  /// Display label for the currently active model (for the composer chip).
  String? get currentModelLabel {
    final opt = modelConfigOption;
    if (opt != null && opt.currentValue.isNotEmpty) {
      return opt.currentLabel;
    }
    final legacyModels = models;
    if (legacyModels != null) {
      for (final model in legacyModels.availableModels) {
        if (model.modelId == legacyModels.currentModelId) {
          return model.name;
        }
      }
      return legacyModels.currentModelId;
    }
    return null;
  }

  ConfigOption? _findConfigOption(String categoryOrId) {
    for (final option in configOptions) {
      if (option.category == categoryOrId || option.id == categoryOrId) {
        return option;
      }
    }
    return null;
  }

  SessionSnapshot copyWith({
    String? acpSessionId,
    String? title,
    SessionStatus? status,
    AgentActivityState? activityState,
    List<TranscriptEntry>? entries,
    SessionModels? models,
    SessionModes? modes,
    List<ConfigOption>? configOptions,
    List<AvailableCommand>? availableCommands,
    List<PlanEntry>? plan,
    SessionUsage? usage,
    PendingPermission? pendingPermission,
    bool clearPendingPermission = false,
    StopReason? lastStopReason,
    AgentError? error,
    bool clearError = false,
  }) => SessionSnapshot(
    id: id,
    agentProfileId: agentProfileId,
    workspacePath: workspacePath,
    acpSessionId: acpSessionId ?? this.acpSessionId,
    title: title ?? this.title,
    status: status ?? this.status,
    activityState: activityState ?? this.activityState,
    entries: entries ?? this.entries,
    models: models ?? this.models,
    modes: modes ?? this.modes,
    configOptions: configOptions ?? this.configOptions,
    availableCommands: availableCommands ?? this.availableCommands,
    plan: plan ?? this.plan,
    usage: usage ?? this.usage,
    pendingPermission: clearPendingPermission
        ? null
        : (pendingPermission ?? this.pendingPermission),
    lastStopReason: lastStopReason ?? this.lastStopReason,
    error: clearError ? null : (error ?? this.error),
  );
}
