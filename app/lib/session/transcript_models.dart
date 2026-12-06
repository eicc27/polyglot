import 'dart:io';

import 'package:acp/acp.dart';
import 'package:path/path.dart' as p;

import '../agents/agent_adapter.dart';
import '../agents/agent_connection.dart';
import '../agents/composer_attachment.dart';
import 'agent_state_event.dart';
import 'user_question.dart';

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

/// Lightweight persisted metadata for an attachment sent with a user prompt.
final class PromptAttachmentSummary {
  const PromptAttachmentSummary({
    required this.kind,
    required this.displayName,
    this.path,
    this.sizeLabel,
  });

  factory PromptAttachmentSummary.fromAttachment(ComposerAttachment att) =>
      PromptAttachmentSummary(
        kind: att.kind,
        displayName: att.displayName,
        path: att.path,
        sizeLabel: att.formattedSize,
      );

  factory PromptAttachmentSummary.fromJson(Map<String, Object?> json) =>
      PromptAttachmentSummary(
        kind: switch (json['kind']) {
          'folder' => ComposerAttachmentKind.folder,
          'image' => ComposerAttachmentKind.image,
          _ => ComposerAttachmentKind.file,
        },
        displayName: (json['displayName'] as String?) ?? 'attachment',
        path: json['path'] as String?,
        sizeLabel: json['sizeLabel'] as String?,
      );

  final ComposerAttachmentKind kind;
  final String displayName;
  final String? path;
  final String? sizeLabel;

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    'displayName': displayName,
    'path': ?path,
    'sizeLabel': ?sizeLabel,
  };
}

/// Prompt submitted by the user.
final class UserPromptEntry extends TranscriptEntry {
  const UserPromptEntry({
    required super.id,
    required super.timestamp,
    required this.text,
    this.attachments = const [],
    this.invokedSkillLabel,
    this.compatNotice,
  });

  final String text;
  final List<PromptAttachmentSummary> attachments;
  final String? invokedSkillLabel;
  final String? compatNotice;
}

/// Inline cross-provider handoff marker rendered when switching providers mid-thread.
final class ProviderHandoffEntry extends TranscriptEntry {
  const ProviderHandoffEntry({
    required super.id,
    required super.timestamp,
    required this.fromAgentId,
    required this.toAgentId,
    required this.toAgentName,
    this.toModelLabel,
    this.summaryNote,
  });

  final String fromAgentId;
  final String toAgentId;
  final String toAgentName;
  final String? toModelLabel;
  final String? summaryNote;
}

/// Collapsible reasoning block (`Thought for Ns`).
final class ThoughtEntry extends TranscriptEntry {
  const ThoughtEntry({
    required super.id,
    required super.timestamp,
    required this.text,
    required this.startedAt,
    this.completedAt,
    this.agentId,
    this.modelId,
    this.modelLabel,
  });

  final String text;
  final DateTime startedAt;
  final DateTime? completedAt;
  final String? agentId;
  final String? modelId;
  final String? modelLabel;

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
    agentId: agentId,
    modelId: modelId,
    modelLabel: modelLabel,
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
    this.agentId,
    this.modelId,
    this.modelLabel,
  });

  final String text;
  final bool isStreaming;
  final String? messageId;
  final String? agentId;
  final String? modelId;
  final String? modelLabel;

  AssistantMessageEntry copyWith({String? text, bool? isStreaming}) =>
      AssistantMessageEntry(
        id: id,
        timestamp: timestamp,
        text: text ?? this.text,
        isStreaming: isStreaming ?? this.isStreaming,
        messageId: messageId,
        agentId: agentId,
        modelId: modelId,
        modelLabel: modelLabel,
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
    this.agentId,
  });

  final String toolCallId;
  final String title;
  final String? kind;
  final ToolCallStatus status;
  final List<ToolCallLocation> locations;
  final List<ToolCallContent> content;
  final Object? rawInput;
  final Object? rawOutput;
  final String? agentId;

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
    agentId: agentId,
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

/// Per-provider native ACP session affinity remembered within one Polyglot
/// thread so switching back and forth between providers (e.g. Antigravity ↔
/// Codex) natively resumes each provider's own ACP session and replays only
/// delta updates made by other providers in between.
final class ProviderSessionAffinity {
  const ProviderSessionAffinity({
    required this.acpSessionId,
    this.syncedEntryCount = 0,
  });

  final String acpSessionId;

  /// Number of entries in [SessionSnapshot.entries] that this provider's native
  /// ACP session has already seen.
  final int syncedEntryCount;

  ProviderSessionAffinity copyWith({
    String? acpSessionId,
    int? syncedEntryCount,
  }) => ProviderSessionAffinity(
    acpSessionId: acpSessionId ?? this.acpSessionId,
    syncedEntryCount: syncedEntryCount ?? this.syncedEntryCount,
  );
}

/// Complete immutable snapshot of one Polyglot session.
final class SessionSnapshot {
  const SessionSnapshot({
    required this.id,
    required this.agentProfileId,
    required this.workspacePath,
    this.acpSessionId,
    this.providerSessions = const <String, ProviderSessionAffinity>{},
    this.title,
    this.status = SessionStatus.idle,
    this.activityState = AgentActivityState.idle,
    this.entries = const [],
    this.models,
    this.modes,
    this.configOptions = const [],
    this.availableCommands = const [],
    this.plan = const [],
    this.activeGoal,
    this.usage = const SessionUsage(),
    this.pendingPermission,
    this.pendingQuestion,
    this.lastStopReason,
    this.error,
    this.isColdRestored = false,
    this.pinned = false,
    this.parentSessionId,
    this.participatingAgentIds = const [],
    this.activeTierLabel,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String agentProfileId;
  final String workspacePath;

  /// Whether this session is attached to a project folder (`false` for folderless chat).
  bool get hasWorkspace => workspacePath.trim().isNotEmpty;
  final String? acpSessionId;
  final Map<String, ProviderSessionAffinity> providerSessions;
  final String? title;
  final SessionStatus status;
  final AgentActivityState activityState;
  final List<TranscriptEntry> entries;
  final SessionModels? models;
  final SessionModes? modes;
  final List<ConfigOption> configOptions;
  final List<AvailableCommand> availableCommands;
  final List<PlanEntry> plan;
  final GoalSnapshot? activeGoal;
  final SessionUsage usage;
  final PendingPermission? pendingPermission;
  final PendingQuestionPrompt? pendingQuestion;
  final StopReason? lastStopReason;
  final AgentError? error;
  final bool isColdRestored;
  final bool pinned;
  final String? parentSessionId;
  final List<String> participatingAgentIds;
  final String? activeTierLabel;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Ordered unique provider IDs that have participated in this thread.
  List<String> get effectiveParticipatingAgentIds {
    final result = <String>[];
    for (final aid in participatingAgentIds) {
      if (aid.isNotEmpty && !result.contains(aid)) result.add(aid);
    }
    if (agentProfileId.isNotEmpty && !result.contains(agentProfileId)) {
      result.add(agentProfileId);
    }
    return List<String>.unmodifiable(result);
  }

  bool get isConnected => acpSessionId != null && !isColdRestored;
  bool get isBusy =>
      status == SessionStatus.connecting ||
      status == SessionStatus.running ||
      status == SessionStatus.needsPermission;

  /// Returns the modern ACP `model` config option if offered by the agent.
  ConfigOption? get modelConfigOption =>
      AgentAdapter.findOptionForSlot(configOptions, AgentConfigSlot.model);

  /// Returns the modern ACP `thought_level` config option if offered.
  ConfigOption? get thoughtLevelConfigOption => AgentAdapter.findOptionForSlot(
    configOptions,
    AgentConfigSlot.thoughtLevel,
  );

  /// Returns the ACP `speed` (`fast-mode`) config option if offered (Codex).
  ConfigOption? get speedConfigOption =>
      AgentAdapter.findOptionForSlot(configOptions, AgentConfigSlot.speed);

  /// Returns the modern ACP `mode` config option if offered.
  ConfigOption? get modeConfigOption =>
      AgentAdapter.findOptionForSlot(configOptions, AgentConfigSlot.mode);

  /// Returns the ACP `collaboration_mode` option if offered (Codex Plan mode).
  ConfigOption? get collaborationModeConfigOption =>
      AgentAdapter.findOptionForSlot(
        configOptions,
        AgentConfigSlot.collaborationMode,
      );

  /// Whether fast/priority speed mode is currently active (e.g. Codex `fast-mode`).
  bool get isFastModeEnabled {
    final opt = speedConfigOption;
    if (opt == null) return false;
    final val = opt.currentValue.toLowerCase().trim();
    return val == 'on' || val == 'true' || val == 'fast' || val == 'enabled';
  }

  /// Whether Codex's separate `collaboration_mode` is switched to `Plan`.
  bool get isCollaborationPlanEnabled {
    final opt = collaborationModeConfigOption;
    if (opt == null) return false;
    return opt.currentValue.toLowerCase().contains('plan');
  }

  /// Active model value ID if known.
  String? get currentModelId {
    final opt = modelConfigOption;
    if (opt != null && opt.currentValue.isNotEmpty) return opt.currentValue;
    return models?.currentModelId;
  }

  /// Builds a concise structured handoff prompt for cross-provider relay,
  /// `Fork & Review`, or Tier-3 cold restart fallback when native ACP resume is
  /// unavailable or expired.
  ///
  /// When [fromEntryIndex] > 0 (`isDelta: true`), only turns and diffs added
  /// after that watermark are included so a natively resumed provider receives
  /// strictly the updates made while another provider was active.
  String buildHandoffContext({
    bool includeSummary = true,
    bool includeDiffs = true,
    bool includeTerminalOutput = false,
    int maxTurns = 12,
    int fromEntryIndex = 0,
    bool isDelta = false,
  }) {
    final start = fromEntryIndex.clamp(0, entries.length);
    final scopedEntries = start > 0 ? entries.sublist(start) : entries;
    final buf = StringBuffer();
    if (includeSummary) {
      // Collect dialogue entries separately from tool summaries so verbose tool
      // activity can never evict prior user/assistant conversation turns.
      final chronological = <({bool isDialogue, String line})>[];
      for (final entry in scopedEntries) {
        switch (entry) {
          case UserPromptEntry(:final text):
            chronological.add((
              isDialogue: true,
              line: 'User: ${_truncateText(text, 1200)}',
            ));
          case AssistantMessageEntry(:final text, :final modelLabel):
            final who = modelLabel != null && modelLabel.isNotEmpty
                ? 'Assistant ($modelLabel)'
                : 'Assistant';
            chronological.add((
              isDialogue: true,
              line: '$who: ${_truncateText(text, 1600)}',
            ));
          case ToolCallEntry(:final title, :final status, :final outputText):
            final toolBuf = StringBuffer('Tool [${status.wireValue}]: $title');
            if (includeTerminalOutput &&
                outputText != null &&
                outputText.trim().isNotEmpty) {
              toolBuf.write('\n  Output: ${_truncateText(outputText, 240)}');
            }
            chronological.add((isDialogue: false, line: toolBuf.toString()));
          case ThoughtEntry() || ProviderHandoffEntry():
            break;
        }
      }

      final dialogueQuota = maxTurns * 2;
      const toolQuota = 8;
      var dialogueKept = 0;
      var toolKept = 0;
      final keptReversed = <String>[];
      for (var i = chronological.length - 1; i >= 0; i--) {
        final item = chronological[i];
        if (item.isDialogue) {
          if (dialogueKept < dialogueQuota) {
            keptReversed.add(item.line);
            dialogueKept++;
          }
        } else if (toolKept < toolQuota) {
          keptReversed.add(item.line);
          toolKept++;
        }
      }
      final recent = keptReversed.reversed.toList(growable: false);
      if (recent.isNotEmpty) {
        buf.writeln(
          isDelta
              ? '## Updates Since Your Last Turn (via Other Provider)'
              : '## Previous Conversation Summary',
        );
        for (final line in recent) {
          buf.writeln('- $line');
        }
        buf.writeln();
      }
    }

    if (includeDiffs) {
      final diffs = start > 0 ? diffsSince(start) : allDiffs;
      if (diffs.isNotEmpty) {
        buf.writeln('## Modified Files & Diffs (${diffs.length})');
        for (final diff in diffs.take(8)) {
          buf.writeln(
            '### ${diff.displayPath} (+${diff.addedLines} -${diff.removedLines})',
          );
          if (diff.oldText != null && diff.oldText!.isNotEmpty) {
            buf.writeln(
              'Before:\n```\n${_truncateText(diff.oldText!, 600)}\n```',
            );
          }
          buf.writeln('After:\n```\n${_truncateText(diff.newText, 800)}\n```');
        }
        buf.writeln();
      }
    }
    return buf.toString().trim();
  }

  /// Diffs introduced at or after [fromEntryIndex] in [entries].
  List<SessionDiffEntry> diffsSince(int fromEntryIndex) {
    final start = fromEntryIndex.clamp(0, entries.length);
    final result = <SessionDiffEntry>[];
    for (var idx = start; idx < entries.length; idx++) {
      final entry = entries[idx];
      if (entry is! ToolCallEntry || entry.diffs.isEmpty) continue;
      for (var i = 0; i < entry.diffs.length; i++) {
        final d = entry.diffs[i];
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
    return List<SessionDiffEntry>.unmodifiable(result);
  }

  static String _truncateText(String input, int maxChars) {
    final clean = input.trim();
    if (clean.length <= maxChars) return clean;
    return '${clean.substring(0, maxChars)}…';
  }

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

  SessionSnapshot copyWith({
    String? agentProfileId,
    String? acpSessionId,
    bool clearAcpSessionId = false,
    Map<String, ProviderSessionAffinity>? providerSessions,
    String? title,
    SessionStatus? status,
    AgentActivityState? activityState,
    List<TranscriptEntry>? entries,
    SessionModels? models,
    SessionModes? modes,
    List<ConfigOption>? configOptions,
    List<AvailableCommand>? availableCommands,
    List<PlanEntry>? plan,
    GoalSnapshot? activeGoal,
    bool clearActiveGoal = false,
    SessionUsage? usage,
    PendingPermission? pendingPermission,
    bool clearPendingPermission = false,
    PendingQuestionPrompt? pendingQuestion,
    bool clearPendingQuestion = false,
    StopReason? lastStopReason,
    AgentError? error,
    bool clearError = false,
    bool? isColdRestored,
    bool? pinned,
    String? parentSessionId,
    List<String>? participatingAgentIds,
    String? activeTierLabel,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => SessionSnapshot(
    id: id,
    agentProfileId: agentProfileId ?? this.agentProfileId,
    workspacePath: workspacePath,
    acpSessionId: clearAcpSessionId
        ? null
        : (acpSessionId ?? this.acpSessionId),
    providerSessions: providerSessions ?? this.providerSessions,
    title: title ?? this.title,
    status: status ?? this.status,
    activityState: activityState ?? this.activityState,
    entries: entries ?? this.entries,
    models: models ?? this.models,
    modes: modes ?? this.modes,
    configOptions: configOptions ?? this.configOptions,
    availableCommands: availableCommands ?? this.availableCommands,
    plan: plan ?? this.plan,
    activeGoal: clearActiveGoal ? null : (activeGoal ?? this.activeGoal),
    usage: usage ?? this.usage,
    pendingPermission: clearPendingPermission
        ? null
        : (pendingPermission ?? this.pendingPermission),
    pendingQuestion: clearPendingQuestion
        ? null
        : (pendingQuestion ?? this.pendingQuestion),
    lastStopReason: lastStopReason ?? this.lastStopReason,
    error: clearError ? null : (error ?? this.error),
    isColdRestored: isColdRestored ?? this.isColdRestored,
    pinned: pinned ?? this.pinned,
    parentSessionId: parentSessionId ?? this.parentSessionId,
    participatingAgentIds: participatingAgentIds ?? this.participatingAgentIds,
    activeTierLabel: activeTierLabel ?? this.activeTierLabel,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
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
