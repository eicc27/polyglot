import 'dart:io';

import 'package:acp/acp.dart';
import 'package:path/path.dart' as p;

import '../agents/agent_connection.dart';
import 'agent_state_event.dart';

/// High-level lifecycle status of a chat session.
enum SessionStatus { idle, connecting, running, needsPermission, error }

/// Normalizes ACP file paths across platforms (strips leading `/C:/` drive
/// prefixes emitted by some Windows agents and normalizes separators).
String normalizeAcpPath(String raw) {
  var cleaned = raw.trim();
  if (cleaned.startsWith('file://')) {
    cleaned = Uri.tryParse(cleaned)?.toFilePath() ?? cleaned;
  }
  if (RegExp(r'^/[A-Za-z]:[/\\]').hasMatch(cleaned)) {
    cleaned = cleaned.substring(1);
  }
  return cleaned.replaceAll('\\', '/');
}

/// Computes a display path relative to [workspacePath] when possible.
String displayRelativePath(String rawPath, String workspacePath) {
  final normPath = normalizeAcpPath(rawPath);
  final normWs = normalizeAcpPath(workspacePath).replaceFirst(RegExp(r'/$'), '');
  final comparePath = Platform.isWindows ? normPath.toLowerCase() : normPath;
  final compareWs = Platform.isWindows ? normWs.toLowerCase() : normWs;
  if (compareWs.isNotEmpty && comparePath.startsWith('$compareWs/')) {
    return normPath.substring(normWs.length + 1);
  }
  return normPath;
}

/// Counts added and removed lines in a single-hunk diff replacement.
(int added, int removed) countDiffLineDelta(String? oldText, String newText) {
  final oldLines = (oldText == null || oldText.isEmpty)
      ? const <String>[]
      : oldText.split('\n');
  final newLines = newText.isEmpty ? const <String>[] : newText.split('\n');
  if (oldLines.isEmpty) return (newLines.length, 0);
  if (newLines.isEmpty) return (0, oldLines.length);

  var prefix = 0;
  while (prefix < oldLines.length &&
      prefix < newLines.length &&
      oldLines[prefix] == newLines[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < oldLines.length - prefix &&
      suffix < newLines.length - prefix &&
      oldLines[oldLines.length - 1 - suffix] ==
          newLines[newLines.length - 1 - suffix]) {
    suffix++;
  }
  final removed = (oldLines.length - prefix - suffix).clamp(0, oldLines.length);
  final added = (newLines.length - prefix - suffix).clamp(0, newLines.length);
  return (added, removed);
}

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

/// Tool invocation row tracked in the transcript (expandable in M2).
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

  /// All diff payloads attached to this tool call.
  List<ToolCallDiffContent> get diffs =>
      content.whereType<ToolCallDiffContent>().toList(growable: false);

  /// All terminal content payloads attached to this tool call.
  List<ToolCallTerminalContent> get terminals =>
      content.whereType<ToolCallTerminalContent>().toList(growable: false);

  bool get hasDiff => diffs.isNotEmpty;

  bool get isExecuteKind =>
      kind == 'execute' || terminals.isNotEmpty || commandPreview != null;

  bool get isEditKind => kind == 'edit' || kind == 'delete' || hasDiff;

  /// Total lines added / removed across all diffs on this tool call.
  (int added, int removed) get diffDelta {
    var added = 0;
    var removed = 0;
    for (final diff in diffs) {
      final (a, r) = countDiffLineDelta(diff.oldText, diff.newText);
      added += a;
      removed += r;
    }
    return (added, removed);
  }

  /// Extracts shell command text from [rawInput] or [terminals], if any.
  String? get commandPreview {
    for (final t in terminals) {
      if (t.command != null && t.command!.trim().isNotEmpty) {
        return t.command!.trim();
      }
    }
    final input = rawInput;
    if (input is Map<Object?, Object?>) {
      for (final key in const [
        'CommandLine',
        'commandLine',
        'command',
        'cmd',
        'script',
      ]) {
        final v = input[key];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
    }
    return null;
  }

  /// Combined text or terminal output attached to this tool call.
  String? get outputText {
    final parts = <String>[];
    for (final item in content) {
      switch (item) {
        case ToolCallTerminalContent(:final output?) when output.isNotEmpty:
          parts.add(output);
        case ToolCallBlockContent(block: TextContent(:final text))
            when text.isNotEmpty:
          parts.add(text);
        default:
          break;
      }
    }
    if (parts.isNotEmpty) return parts.join('\n');
    final raw = rawOutput;
    if (raw is String && raw.trim().isNotEmpty) return raw;
    if (raw is Map<Object?, Object?>) {
      for (final key in const ['output', 'stdout', 'stderr', 'text']) {
        final v = raw[key];
        if (v is String && v.trim().isNotEmpty) return v;
      }
    }
    return null;
  }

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

/// Diff entry surfaced in the Review tab and expandable tool rows.
final class SessionDiffEntry {
  const SessionDiffEntry({
    required this.id,
    required this.toolCallId,
    required this.path,
    required this.displayPath,
    required this.newText,
    required this.status,
    required this.addedLines,
    required this.removedLines,
    this.oldText,
  });

  final String id;
  final String toolCallId;
  final String path;
  final String displayPath;
  final String? oldText;
  final String newText;
  final ToolCallStatus status;
  final int addedLines;
  final int removedLines;

  bool get isPending =>
      status == ToolCallStatus.pending || status == ToolCallStatus.inProgress;

  String get fileName {
    final base = p.posix.basename(normalizeAcpPath(path));
    return base.isNotEmpty ? base : displayPath;
  }
}

/// Deduplicated file touched during a session (surfaced in the Changes tab).
final class SessionFileChange {
  const SessionFileChange({
    required this.path,
    required this.displayPath,
    required this.status,
    required this.kind,
    required this.addedLines,
    required this.removedLines,
    required this.hasDiff,
    this.latestToolCallId,
  });

  final String path;
  final String displayPath;
  final ToolCallStatus status;
  final String kind;
  final int addedLines;
  final int removedLines;
  final bool hasDiff;
  final String? latestToolCallId;

  bool get isPending =>
      status == ToolCallStatus.pending || status == ToolCallStatus.inProgress;

  String get fileName {
    final base = p.posix.basename(normalizeAcpPath(path));
    return base.isNotEmpty ? base : displayPath;
  }
}

/// Aggregated plan step progress for the Title Bar pill and Plan tab.
final class PlanProgress {
  const PlanProgress({
    required this.completed,
    required this.inProgress,
    required this.total,
  });

  final int completed;
  final int inProgress;
  final int total;

  bool get isEmpty => total == 0;
  bool get isNotEmpty => total > 0;
  bool get hasActiveWork => inProgress > 0;
  double get fraction => total == 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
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

  /// Display label for the active thinking effort level, if offered.
  String? get currentThoughtLevelLabel {
    final opt = thoughtLevelConfigOption;
    if (opt == null || opt.options.isEmpty) return null;
    return opt.currentLabel;
  }

  /// Active execution mode ID (`default`, `plan`, `auto`, `accept-edits`, ...).
  String? get currentModeId {
    final opt = modeConfigOption;
    if (opt != null && opt.currentValue.isNotEmpty) {
      return opt.currentValue;
    }
    return modes?.currentModeId;
  }

  /// Display label for the active execution mode, if offered.
  String? get currentModeLabel {
    final opt = modeConfigOption;
    if (opt != null && opt.currentValue.isNotEmpty) {
      return opt.currentLabel;
    }
    final legacy = modes;
    if (legacy != null) {
      for (final mode in legacy.availableModes) {
        if (mode.id == legacy.currentModeId) return mode.name;
      }
      return legacy.currentModeId;
    }
    return null;
  }

  /// Unified selectable modes list (modern `configOptions` preferred over legacy).
  List<ModeInfo> get availableModes {
    final opt = modeConfigOption;
    if (opt != null && opt.options.isNotEmpty) {
      return [
        for (final choice in opt.options)
          ModeInfo(
            id: choice.value,
            name: choice.name,
            description: choice.description,
          ),
      ];
    }
    return modes?.availableModes ?? const [];
  }

  /// Summary progress of [plan] entries for the Title Bar pill & Plan tab.
  PlanProgress get planProgress {
    var completed = 0;
    var inProgress = 0;
    for (final entry in plan) {
      if (entry.status == 'completed' || entry.status == 'done') {
        completed++;
      } else if (entry.status == 'in_progress') {
        inProgress++;
      }
    }
    return PlanProgress(
      completed: completed,
      inProgress: inProgress,
      total: plan.length,
    );
  }

  /// All file diffs across tool calls and any pending permission request.
  List<SessionDiffEntry> get allDiffs {
    final result = <SessionDiffEntry>[];
    final seenToolCalls = <String>{};
    for (final entry in entries) {
      if (entry is! ToolCallEntry) continue;
      final diffs = entry.diffs;
      if (diffs.isEmpty) continue;
      seenToolCalls.add(entry.toolCallId);
      for (var i = 0; i < diffs.length; i++) {
        final d = diffs[i];
        final norm = normalizeAcpPath(d.path);
        final (added, removed) = countDiffLineDelta(d.oldText, d.newText);
        result.add(
          SessionDiffEntry(
            id: '${entry.toolCallId}-diff-$i',
            toolCallId: entry.toolCallId,
            path: norm,
            displayPath: displayRelativePath(norm, workspacePath),
            oldText: d.oldText,
            newText: d.newText,
            status: entry.status,
            addedLines: added,
            removedLines: removed,
          ),
        );
      }
    }

    // Also include pending permission diffs if not yet present in tool calls.
    final pending = pendingPermission?.request;
    if (pending != null) {
      final tcId = pending.toolCallId ?? 'pending-permission';
      if (!seenToolCalls.contains(tcId)) {
        final pDiffs = pending.diffs;
        for (var i = 0; i < pDiffs.length; i++) {
          final d = pDiffs[i];
          final norm = normalizeAcpPath(d.path);
          final (added, removed) = countDiffLineDelta(d.oldText, d.newText);
          result.add(
            SessionDiffEntry(
              id: '$tcId-diff-$i',
              toolCallId: tcId,
              path: norm,
              displayPath: displayRelativePath(norm, workspacePath),
              oldText: d.oldText,
              newText: d.newText,
              status: ToolCallStatus.pending,
              addedLines: added,
              removedLines: removed,
            ),
          );
        }
      }
    }
    return List<SessionDiffEntry>.unmodifiable(result);
  }

  /// Deduplicated files modified or targeted by edit/delete tool calls in this session.
  List<SessionFileChange> get touchedFiles {
    final byKey = <String, _MutableFileChange>{};
    for (final entry in entries) {
      if (entry is! ToolCallEntry || !entry.isEditKind) continue;
      final paths = <String>{
        for (final d in entry.diffs) normalizeAcpPath(d.path),
        for (final loc in entry.locations) normalizeAcpPath(loc.path),
      };
      for (final path in paths) {
        if (path.isEmpty) continue;
        final key = Platform.isWindows ? path.toLowerCase() : path;
        final acc = byKey.putIfAbsent(
          key,
          () => _MutableFileChange(
            path: path,
            displayPath: displayRelativePath(path, workspacePath),
            kind: entry.kind ?? 'edit',
          ),
        );
        acc.status = entry.status;
        acc.latestToolCallId = entry.toolCallId;
        for (final d in entry.diffs) {
          if (normalizeAcpPath(d.path).toLowerCase() == path.toLowerCase()) {
            final (a, r) = countDiffLineDelta(d.oldText, d.newText);
            acc.added += a;
            acc.removed += r;
            acc.hasDiff = true;
          }
        }
      }
    }
    return byKey.values
        .map(
          (item) => SessionFileChange(
            path: item.path,
            displayPath: item.displayPath,
            status: item.status,
            kind: item.kind,
            addedLines: item.added,
            removedLines: item.removed,
            hasDiff: item.hasDiff,
            latestToolCallId: item.latestToolCallId,
          ),
        )
        .toList(growable: false);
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

final class _MutableFileChange {
  _MutableFileChange({
    required this.path,
    required this.displayPath,
    required this.kind,
  });

  final String path;
  final String displayPath;
  final String kind;
  ToolCallStatus status = ToolCallStatus.pending;
  int added = 0;
  int removed = 0;
  bool hasDiff = false;
  String? latestToolCallId;
}
