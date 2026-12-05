import 'package:acp/acp.dart';

import '../agents/agent_connection.dart';
import 'agent_state_event.dart';
import 'transcript_models.dart';

/// Output of a pure session state transition.
final class SessionReduceResult {
  const SessionReduceResult(this.state, {this.activityTransition});

  final SessionSnapshot state;
  final AgentActivityState? activityTransition;
}

/// Pure, deterministic reducer mapping ACP updates and lifecycle events onto
/// immutable [SessionSnapshot] state.
abstract final class SessionReducer {
  /// Marks a session as created after `session/new` succeeds.
  static SessionReduceResult applySessionCreated(
    SessionSnapshot state,
    SessionNewResult result,
  ) => SessionReduceResult(
    state.copyWith(
      acpSessionId: result.sessionId,
      status: SessionStatus.idle,
      activityState: AgentActivityState.idle,
      models: result.models,
      modes: result.modes,
      configOptions: result.configOptions,
      clearError: true,
    ),
    activityTransition: AgentActivityState.idle,
  );

  /// Records a new user prompt and transitions the session into an active turn.
  static SessionReduceResult startPrompt(
    SessionSnapshot state, {
    required String text,
    required String entryId,
    required DateTime now,
  }) {
    final finalized = _finalizeStreamingTail(state.entries, now);
    final updated = List<TranscriptEntry>.unmodifiable([
      ...finalized,
      UserPromptEntry(id: entryId, timestamp: now, text: text),
    ]);
    return SessionReduceResult(
      state.copyWith(
        status: SessionStatus.running,
        activityState: AgentActivityState.thinking,
        entries: updated,
        clearError: true,
      ),
      activityTransition: AgentActivityState.thinking,
    );
  }

  /// Reduces one incoming ACP [SessionUpdate] into the next [SessionSnapshot].
  static SessionReduceResult reduceUpdate(
    SessionSnapshot state,
    SessionUpdate update, {
    required DateTime now,
    required String Function() nextEntryId,
  }) => switch (update) {
    final AgentThoughtChunkUpdate chunk => _applyThoughtChunk(
      state,
      chunk,
      now: now,
      nextEntryId: nextEntryId,
    ),
    final AgentMessageChunkUpdate chunk => _applyMessageChunk(
      state,
      chunk,
      now: now,
      nextEntryId: nextEntryId,
    ),
    final UserMessageChunkUpdate chunk => _applyUserChunk(
      state,
      chunk,
      now: now,
      nextEntryId: nextEntryId,
    ),
    final ToolCallStartUpdate tool => _applyToolCallStart(
      state,
      tool,
      now: now,
      nextEntryId: nextEntryId,
    ),
    final ToolCallPatchUpdate patch => _applyToolCallPatch(
      state,
      patch,
      now: now,
      nextEntryId: nextEntryId,
    ),
    final PlanUpdate planUpdate => SessionReduceResult(
      state.copyWith(plan: List<PlanEntry>.unmodifiable(planUpdate.entries)),
    ),
    final AvailableCommandsUpdate cmds => SessionReduceResult(
      state.copyWith(
        availableCommands: List<AvailableCommand>.unmodifiable(cmds.commands),
      ),
    ),
    final CurrentModeUpdate modeUpdate => SessionReduceResult(
      state.copyWith(
        modes: state.modes?.copyWith(currentModeId: modeUpdate.currentModeId),
      ),
    ),
    final ConfigOptionUpdate cfgUpdate => SessionReduceResult(
      state.copyWith(
        configOptions: List<ConfigOption>.unmodifiable(cfgUpdate.configOptions),
      ),
    ),
    final SessionInfoUpdate info => SessionReduceResult(
      info.title != null && info.title!.trim().isNotEmpty
          ? state.copyWith(title: info.title!.trim())
          : state,
    ),
    final UsageUpdate usageUpdate => SessionReduceResult(
      state.copyWith(
        usage: state.usage.copyWith(
          contextUsed: usageUpdate.used,
          contextSize: usageUpdate.size,
        ),
      ),
    ),
    UnknownSessionUpdate() => SessionReduceResult(state),
  };

  /// Finalizes an active turn once `session/prompt` resolves.
  static SessionReduceResult finishPrompt(
    SessionSnapshot state, {
    required SessionPromptResult result,
    required DateTime now,
  }) {
    final finalized = _finalizeStreamingTail(state.entries, now);
    final nextActivity = result.stopReason == StopReason.cancelled
        ? AgentActivityState.idle
        : AgentActivityState.done;
    return SessionReduceResult(
      state.copyWith(
        status: SessionStatus.idle,
        activityState: nextActivity,
        entries: finalized,
        usage: result.usage != null
            ? state.usage.copyWith(lastTurnUsage: result.usage)
            : state.usage,
        lastStopReason: result.stopReason,
        clearPendingPermission: true,
      ),
      activityTransition: nextActivity,
    );
  }

  /// Marks the session as errored after a failed connect or prompt call.
  static SessionReduceResult fail(
    SessionSnapshot state, {
    required AgentError error,
    required DateTime now,
  }) {
    final finalized = _finalizeStreamingTail(state.entries, now);
    return SessionReduceResult(
      state.copyWith(
        status: SessionStatus.error,
        activityState: AgentActivityState.error,
        entries: finalized,
        error: error,
        clearPendingPermission: true,
      ),
      activityTransition: AgentActivityState.error,
    );
  }

  /// Records an active `session/request_permission` prompt awaiting user action.
  static SessionReduceResult setPendingPermission(
    SessionSnapshot state, {
    required PermissionRequest request,
    required DateTime now,
  }) => SessionReduceResult(
    state.copyWith(
      status: SessionStatus.needsPermission,
      activityState: AgentActivityState.needsPermission,
      pendingPermission: PendingPermission(request: request, receivedAt: now),
    ),
    activityTransition: AgentActivityState.needsPermission,
  );

  /// Clears a resolved permission prompt and returns to `working`.
  static SessionReduceResult clearPendingPermission(SessionSnapshot state) =>
      SessionReduceResult(
        state.copyWith(
          status: SessionStatus.running,
          activityState: AgentActivityState.working,
          clearPendingPermission: true,
        ),
        activityTransition: AgentActivityState.working,
      );

  static SessionReduceResult _applyThoughtChunk(
    SessionSnapshot state,
    AgentThoughtChunkUpdate chunk, {
    required DateTime now,
    required String Function() nextEntryId,
  }) {
    final text = _extractText(chunk.content);
    if (text.isEmpty) return SessionReduceResult(state);

    final entries = List<TranscriptEntry>.of(state.entries);
    if (entries.isNotEmpty) {
      final last = entries.last;
      if (last is ThoughtEntry && !last.isCompleted) {
        entries[entries.length - 1] = last.copyWith(text: '${last.text}$text');
        return SessionReduceResult(
          state.copyWith(
            activityState: AgentActivityState.thinking,
            entries: List<TranscriptEntry>.unmodifiable(entries),
          ),
          activityTransition: AgentActivityState.thinking,
        );
      }
      if (last is AssistantMessageEntry && last.isStreaming) {
        entries[entries.length - 1] = last.copyWith(isStreaming: false);
      }
    }

    entries.add(
      ThoughtEntry(
        id: nextEntryId(),
        timestamp: now,
        text: text,
        startedAt: now,
      ),
    );
    return SessionReduceResult(
      state.copyWith(
        activityState: AgentActivityState.thinking,
        entries: List<TranscriptEntry>.unmodifiable(entries),
      ),
      activityTransition: AgentActivityState.thinking,
    );
  }

  static SessionReduceResult _applyMessageChunk(
    SessionSnapshot state,
    AgentMessageChunkUpdate chunk, {
    required DateTime now,
    required String Function() nextEntryId,
  }) {
    final text = _extractText(chunk.content);
    if (text.isEmpty) return SessionReduceResult(state);

    final entries = List<TranscriptEntry>.of(state.entries);
    if (entries.isNotEmpty) {
      final last = entries.last;
      if (last is ThoughtEntry && !last.isCompleted) {
        entries[entries.length - 1] = last.copyWith(completedAt: now);
      } else if (last is AssistantMessageEntry &&
          last.isStreaming &&
          (chunk.messageId == null || last.messageId == chunk.messageId)) {
        entries[entries.length - 1] = last.copyWith(text: '${last.text}$text');
        return SessionReduceResult(
          state.copyWith(
            activityState: AgentActivityState.talking,
            entries: List<TranscriptEntry>.unmodifiable(entries),
          ),
          activityTransition: AgentActivityState.talking,
        );
      } else if (last is AssistantMessageEntry && last.isStreaming) {
        entries[entries.length - 1] = last.copyWith(isStreaming: false);
      }
    }

    entries.add(
      AssistantMessageEntry(
        id: nextEntryId(),
        timestamp: now,
        text: text,
        isStreaming: true,
        messageId: chunk.messageId,
      ),
    );
    return SessionReduceResult(
      state.copyWith(
        activityState: AgentActivityState.talking,
        entries: List<TranscriptEntry>.unmodifiable(entries),
      ),
      activityTransition: AgentActivityState.talking,
    );
  }

  static SessionReduceResult _applyUserChunk(
    SessionSnapshot state,
    UserMessageChunkUpdate chunk, {
    required DateTime now,
    required String Function() nextEntryId,
  }) {
    final text = _extractText(chunk.content);
    if (text.isEmpty) return SessionReduceResult(state);
    final entries = List<TranscriptEntry>.unmodifiable([
      ..._finalizeStreamingTail(state.entries, now),
      UserPromptEntry(id: nextEntryId(), timestamp: now, text: text),
    ]);
    return SessionReduceResult(state.copyWith(entries: entries));
  }

  static SessionReduceResult _applyToolCallStart(
    SessionSnapshot state,
    ToolCallStartUpdate tool, {
    required DateTime now,
    required String Function() nextEntryId,
  }) {
    final entries = List<TranscriptEntry>.of(
      _finalizeStreamingTail(state.entries, now),
    );
    final existingIdx = entries.indexWhere(
      (entry) => entry is ToolCallEntry && entry.toolCallId == tool.toolCallId,
    );
    final nextEntry = ToolCallEntry(
      id: existingIdx >= 0 ? entries[existingIdx].id : nextEntryId(),
      timestamp: existingIdx >= 0 ? entries[existingIdx].timestamp : now,
      toolCallId: tool.toolCallId,
      title: tool.title,
      kind: tool.kind,
      status: tool.status,
      locations: tool.locations,
      content: tool.content,
      rawInput: tool.rawInput,
      rawOutput: tool.rawOutput,
    );
    if (existingIdx >= 0) {
      entries[existingIdx] = nextEntry;
    } else {
      entries.add(nextEntry);
    }

    final transition =
        tool.status == ToolCallStatus.pending ||
            tool.status == ToolCallStatus.inProgress
        ? AgentActivityState.working
        : null;
    return SessionReduceResult(
      state.copyWith(
        activityState: transition ?? state.activityState,
        entries: List<TranscriptEntry>.unmodifiable(entries),
      ),
      activityTransition: transition,
    );
  }

  static SessionReduceResult _applyToolCallPatch(
    SessionSnapshot state,
    ToolCallPatchUpdate patch, {
    required DateTime now,
    required String Function() nextEntryId,
  }) {
    final entries = List<TranscriptEntry>.of(
      _finalizeStreamingTail(state.entries, now),
    );
    final existingIdx = entries.indexWhere(
      (entry) => entry is ToolCallEntry && entry.toolCallId == patch.toolCallId,
    );

    if (existingIdx >= 0) {
      final existing = entries[existingIdx] as ToolCallEntry;
      entries[existingIdx] = existing.copyWith(
        title: patch.title,
        kind: patch.kind,
        status: patch.status,
        locations: patch.locations,
        content: patch.content,
        rawInput: patch.rawInput,
        updateRawInput: patch.hasRawInput,
        rawOutput: patch.rawOutput,
        updateRawOutput: patch.hasRawOutput,
      );
    } else {
      entries.add(
        ToolCallEntry(
          id: nextEntryId(),
          timestamp: now,
          toolCallId: patch.toolCallId,
          title: patch.title ?? 'Tool call',
          kind: patch.kind,
          status: patch.status ?? ToolCallStatus.inProgress,
          locations: patch.locations ?? const [],
          content: patch.content ?? const [],
          rawInput: patch.rawInput,
          rawOutput: patch.rawOutput,
        ),
      );
    }

    final transition =
        patch.status == ToolCallStatus.pending ||
            patch.status == ToolCallStatus.inProgress
        ? AgentActivityState.working
        : null;
    return SessionReduceResult(
      state.copyWith(
        activityState: transition ?? state.activityState,
        entries: List<TranscriptEntry>.unmodifiable(entries),
      ),
      activityTransition: transition,
    );
  }

  static List<TranscriptEntry> _finalizeStreamingTail(
    List<TranscriptEntry> entries,
    DateTime now,
  ) {
    if (entries.isEmpty) return entries;
    final last = entries.last;
    if (last is ThoughtEntry && !last.isCompleted) {
      final copy = List<TranscriptEntry>.of(entries);
      copy[copy.length - 1] = last.copyWith(completedAt: now);
      return List<TranscriptEntry>.unmodifiable(copy);
    }
    if (last is AssistantMessageEntry && last.isStreaming) {
      final copy = List<TranscriptEntry>.of(entries);
      copy[copy.length - 1] = last.copyWith(isStreaming: false);
      return List<TranscriptEntry>.unmodifiable(copy);
    }
    return entries;
  }

  static String _extractText(ContentBlock block) => switch (block) {
    TextContent(:final text) => text,
    ResourceLinkContent(:final name, :final uri) => '[$name]($uri)',
    EmbeddedResourceContent(:final text?) => text,
    EmbeddedResourceContent(:final uri) => uri,
    ImageContent() => '',
    UnknownContent() => '',
  };
}
