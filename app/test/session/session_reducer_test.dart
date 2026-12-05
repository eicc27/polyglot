import 'package:acp/acp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polyglot/agents/agent_connection.dart';
import 'package:polyglot/session/agent_state_event.dart';
import 'package:polyglot/session/session_reducer.dart';
import 'package:polyglot/session/transcript_models.dart';

void main() {
  group('SessionReducer', () {
    late int idSeq;
    String nextId() => 'e-${++idSeq}';

    setUp(() {
      idSeq = 0;
    });

    test(
      'reduces thought chunks, tool calls, message chunks, and turn completion',
      () {
        final t0 = DateTime.utc(2026, 12, 5, 10, 0, 0);
        var state = const SessionSnapshot(
          id: 's1',
          agentProfileId: 'agy',
          workspacePath: '/workspace/polyglot',
        );

        // 1. session/new created
        final created = SessionReducer.applySessionCreated(
          state,
          const SessionNewResult(
            sessionId: 'acp-123',
            models: SessionModels(
              currentModelId: 'gemini-4-neon-high',
              availableModels: [
                ModelInfo(
                  modelId: 'gemini-4-neon-high',
                  name: 'Gemini 4 Neon (High)',
                ),
              ],
            ),
            configOptions: [
              ConfigOption(
                id: 'model',
                name: 'Model',
                category: 'model',
                type: 'select',
                currentValue: 'gemini-4-neon',
                options: [
                  ConfigOptionChoice(
                    value: 'gemini-4-neon',
                    name: 'Gemini 4 Neon',
                  ),
                ],
              ),
            ],
          ),
        );
        state = created.state;
        expect(state.acpSessionId, equals('acp-123'));
        expect(state.currentModelLabel, equals('Gemini 4 Neon'));
        expect(created.activityTransition, equals(AgentActivityState.idle));

        // 2. Start user prompt
        final started = SessionReducer.startPrompt(
          state,
          text: 'Read README.md',
          entryId: nextId(),
          now: t0,
        );
        state = started.state;
        expect(state.status, equals(SessionStatus.running));
        expect(started.activityTransition, equals(AgentActivityState.thinking));
        expect(state.entries.single, isA<UserPromptEntry>());

        // 3. Stream thought chunks across 4 seconds
        final thought1 = SessionReducer.reduceUpdate(
          state,
          const AgentThoughtChunkUpdate(content: TextContent('Checking ')),
          now: t0.add(const Duration(seconds: 1)),
          nextEntryId: nextId,
        );
        state = thought1.state;
        expect(
          thought1.activityTransition,
          equals(AgentActivityState.thinking),
        );

        final thought2 = SessionReducer.reduceUpdate(
          state,
          const AgentThoughtChunkUpdate(content: TextContent('README.md...')),
          now: t0.add(const Duration(seconds: 3)),
          nextEntryId: nextId,
        );
        state = thought2.state;
        expect(state.entries, hasLength(2));
        final activeThought = state.entries.last as ThoughtEntry;
        expect(activeThought.text, equals('Checking README.md...'));
        expect(activeThought.isCompleted, isFalse);

        // 4. Tool call starts (finalizes thought duration at t0+5s)
        final toolStart = SessionReducer.reduceUpdate(
          state,
          const ToolCallStartUpdate(
            toolCallId: 'call_1',
            title: 'File README.md',
            kind: 'read',
            status: ToolCallStatus.inProgress,
          ),
          now: t0.add(const Duration(seconds: 5)),
          nextEntryId: nextId,
        );
        state = toolStart.state;
        expect(
          toolStart.activityTransition,
          equals(AgentActivityState.working),
        );
        final completedThought = state.entries[1] as ThoughtEntry;
        expect(completedThought.isCompleted, isTrue);
        expect(
          completedThought.durationAt(t0.add(const Duration(seconds: 99))),
          equals(const Duration(seconds: 4)),
        );

        // 5. Tool call completes via patch update (upserts in place)
        final toolPatch = SessionReducer.reduceUpdate(
          state,
          const ToolCallPatchUpdate(
            toolCallId: 'call_1',
            status: ToolCallStatus.completed,
            content: [ToolCallBlockContent(TextContent('# Polyglot'))],
          ),
          now: t0.add(const Duration(seconds: 6)),
          nextEntryId: nextId,
        );
        state = toolPatch.state;
        expect(state.entries, hasLength(3));
        final patchedTool = state.entries[2] as ToolCallEntry;
        expect(patchedTool.status, equals(ToolCallStatus.completed));
        expect(patchedTool.title, equals('File README.md'));
        expect(patchedTool.content, hasLength(1));

        // 6. Session info title + message chunks
        state = SessionReducer.reduceUpdate(
          state,
          const SessionInfoUpdate(title: 'Read README'),
          now: t0.add(const Duration(seconds: 6)),
          nextEntryId: nextId,
        ).state;
        expect(state.title, equals('Read README'));

        final msg1 = SessionReducer.reduceUpdate(
          state,
          const AgentMessageChunkUpdate(content: TextContent('Heading: ')),
          now: t0.add(const Duration(seconds: 7)),
          nextEntryId: nextId,
        );
        state = msg1.state;
        expect(msg1.activityTransition, equals(AgentActivityState.talking));

        final msg2 = SessionReducer.reduceUpdate(
          state,
          const AgentMessageChunkUpdate(content: TextContent('**Polyglot**')),
          now: t0.add(const Duration(seconds: 8)),
          nextEntryId: nextId,
        );
        state = msg2.state;
        expect(state.entries, hasLength(4));
        final streamingMsg = state.entries.last as AssistantMessageEntry;
        expect(streamingMsg.text, equals('Heading: **Polyglot**'));
        expect(streamingMsg.isStreaming, isTrue);

        // 7. Usage + finish prompt
        state = SessionReducer.reduceUpdate(
          state,
          const UsageUpdate(used: 15000, size: 1048576),
          now: t0.add(const Duration(seconds: 8)),
          nextEntryId: nextId,
        ).state;
        final finished = SessionReducer.finishPrompt(
          state,
          result: const SessionPromptResult(
            stopReason: StopReason.endTurn,
            usage: TokenUsage(totalTokens: 15000),
          ),
          now: t0.add(const Duration(seconds: 9)),
        );
        state = finished.state;

        expect(state.status, equals(SessionStatus.idle));
        expect(finished.activityTransition, equals(AgentActivityState.done));
        expect(
          (state.entries.last as AssistantMessageEntry).isStreaming,
          isFalse,
        );
        expect(state.usage.contextUsed, equals(15000));
        expect(state.usage.lastTurnUsage?.totalTokens, equals(15000));
        expect(state.lastStopReason, equals(StopReason.endTurn));
      },
    );

    test('transitions cleanly for permissions, cancellation, and errors', () {
      final t0 = DateTime.utc(2026, 12, 5, 10, 0, 0);
      var state = const SessionSnapshot(
        id: 's1',
        agentProfileId: 'agy',
        workspacePath: '/workspace',
        acpSessionId: 'acp-1',
      );

      state = SessionReducer.startPrompt(
        state,
        text: 'Edit file',
        entryId: nextId(),
        now: t0,
      ).state;

      final perm = SessionReducer.setPendingPermission(
        state,
        request: const PermissionRequest(
          sessionId: 'acp-1',
          toolCall: <String, Object?>{'title': 'Edit foo.dart'},
          options: [
            PermissionOption(
              optionId: 'allow',
              name: 'Allow',
              kind: 'allow_once',
            ),
          ],
        ),
        now: t0.add(const Duration(seconds: 1)),
      );
      expect(perm.state.status, equals(SessionStatus.needsPermission));
      expect(
        perm.activityTransition,
        equals(AgentActivityState.needsPermission),
      );

      final resumed = SessionReducer.clearPendingPermission(perm.state);
      expect(resumed.state.status, equals(SessionStatus.running));
      expect(resumed.state.pendingPermission, isNull);
      expect(resumed.activityTransition, equals(AgentActivityState.working));

      final cancelled = SessionReducer.finishPrompt(
        resumed.state,
        result: const SessionPromptResult(stopReason: StopReason.cancelled),
        now: t0.add(const Duration(seconds: 2)),
      );
      expect(cancelled.state.status, equals(SessionStatus.idle));
      expect(cancelled.activityTransition, equals(AgentActivityState.idle));

      final failed = SessionReducer.fail(
        cancelled.state,
        error: const AgentError(
          message: 'Auth expired',
          isAuthError: true,
          fixHint: 'Run agy',
        ),
        now: t0.add(const Duration(seconds: 3)),
      );
      expect(failed.state.status, equals(SessionStatus.error));
      expect(failed.state.error?.isAuthError, isTrue);
      expect(failed.activityTransition, equals(AgentActivityState.error));
    });

    test(
      'preserves permission diffs across tool_call_update, tracks plan progress, modes, thought_level, and deduplicates file changes',
      () {
        final t0 = DateTime.utc(2026, 12, 5, 11, 0, 0);
        var state = const SessionSnapshot(
          id: 's2',
          agentProfileId: 'agy',
          workspacePath: r'C:\workspace\polyglot',
        );

        state = SessionReducer.applySessionCreated(
          state,
          const SessionNewResult(
            sessionId: 'acp-m2',
            modes: SessionModes(
              currentModeId: 'default',
              availableModes: [
                ModeInfo(id: 'default', name: 'Default'),
                ModeInfo(id: 'plan', name: 'Plan'),
              ],
            ),
            configOptions: [
              ConfigOption(
                id: 'model',
                name: 'Model',
                category: 'model',
                type: 'select',
                currentValue: 'gemini-4-neon',
                options: [
                  ConfigOptionChoice(
                    value: 'gemini-4-neon',
                    name: 'Gemini 4 Neon',
                  ),
                ],
              ),
              ConfigOption(
                id: 'thought_level',
                name: 'Thinking Level',
                category: 'thought_level',
                type: 'select',
                currentValue: 'high',
                options: [
                  ConfigOptionChoice(value: 'low', name: 'Low'),
                  ConfigOptionChoice(value: 'high', name: 'High'),
                  ConfigOptionChoice(value: 'xhigh', name: 'Extra'),
                ],
              ),
              ConfigOption(
                id: 'mode',
                name: 'Mode',
                category: 'mode',
                type: 'select',
                currentValue: 'default',
                options: [
                  ConfigOptionChoice(value: 'default', name: 'Default'),
                  ConfigOptionChoice(value: 'plan', name: 'Plan'),
                ],
              ),
            ],
          ),
        ).state;

        expect(state.currentThoughtLevelLabel, equals('High'));
        expect(state.currentModeLabel, equals('Default'));

        // Mode update syncs both legacy modes and configOptions
        state = SessionReducer.reduceUpdate(
          state,
          const CurrentModeUpdate(currentModeId: 'plan'),
          now: t0,
          nextEntryId: nextId,
        ).state;
        expect(state.currentModeId, equals('plan'));
        expect(state.currentModeLabel, equals('Plan'));
        expect(state.modes?.currentModeId, equals('plan'));

        // Plan progress calculation
        state = SessionReducer.reduceUpdate(
          state,
          const PlanUpdate(
            entries: [
              PlanEntry(content: 'Inspect files', status: 'completed'),
              PlanEntry(content: 'Edit hello.txt', status: 'in_progress'),
              PlanEntry(content: 'Run tests', status: 'pending'),
            ],
          ),
          now: t0.add(const Duration(seconds: 1)),
          nextEntryId: nextId,
        ).state;
        expect(state.planProgress.completed, equals(1));
        expect(state.planProgress.inProgress, equals(1));
        expect(state.planProgress.total, equals(3));

        // Tool call starts -> permission attaches diff -> status patch sends text only
        state = SessionReducer.reduceUpdate(
          state,
          const ToolCallStartUpdate(
            toolCallId: 'call_edit_1',
            title: 'File hello.txt',
            kind: 'edit',
            status: ToolCallStatus.pending,
            locations: [ToolCallLocation(path: 'C:/workspace/polyglot/hello.txt')],
          ),
          now: t0.add(const Duration(seconds: 2)),
          nextEntryId: nextId,
        ).state;

        state = SessionReducer.setPendingPermission(
          state,
          request: const PermissionRequest(
            sessionId: 'acp-m2',
            toolCall: <String, Object?>{
              'toolCallId': 'call_edit_1',
              'kind': 'edit',
              'title': 'File hello.txt',
              'content': <Object?>[
                <String, Object?>{
                  'type': 'diff',
                  'path': r'C:\workspace\polyglot\hello.txt',
                  'oldText': 'hello\nworld',
                  'newText': 'hello\npolyglot\nM2',
                },
              ],
            },
            options: [
              PermissionOption(
                optionId: 'allow',
                name: 'Allow',
                kind: 'allow_once',
              ),
            ],
          ),
          now: t0.add(const Duration(seconds: 3)),
        ).state;

        // Subsequent tool_call_update carries text output and leading `/C:/` path
        state = SessionReducer.reduceUpdate(
          state,
          const ToolCallPatchUpdate(
            toolCallId: 'call_edit_1',
            status: ToolCallStatus.completed,
            locations: [
              ToolCallLocation(path: '/C:/workspace/polyglot/hello.txt'),
            ],
            content: [ToolCallBlockContent(TextContent('Applied edit.'))],
          ),
          now: t0.add(const Duration(seconds: 4)),
          nextEntryId: nextId,
        ).state;

        // Diff must still be preserved after text-only patch!
        expect(state.allDiffs, hasLength(1));
        expect(state.allDiffs.single.displayPath, equals('hello.txt'));
        expect(state.allDiffs.single.addedLines, equals(2));
        expect(state.allDiffs.single.removedLines, equals(1));

        // Windows slash/prefix variants deduplicate cleanly to 1 touched file
        expect(state.touchedFiles, hasLength(1));
        expect(state.touchedFiles.single.displayPath, equals('hello.txt'));
        expect(state.touchedFiles.single.hasDiff, isTrue);
      },
    );

    test(
      'maps live agy update_steps tool calls directly into Plan without transcript clutter',
      () {
        final t0 = DateTime.utc(2026, 12, 6, 0, 1, 0);
        var state = const SessionSnapshot(
          id: 's-plan',
          agentProfileId: 'agy',
          workspacePath: r'C:\Users\chen\Documents\Code',
          acpSessionId: 'acp-plan',
        );

        state = SessionReducer.reduceUpdate(
          state,
          const ToolCallStartUpdate(
            toolCallId: 'call_8673964839090101996',
            name: 'update_steps',
            title: 'Run update_steps',
            kind: 'other',
            status: ToolCallStatus.completed,
            rawInput: <String, Object?>{
              'steps': <Object?>[
                <String, Object?>{
                  'status': 'done',
                  'title': 'Say hello to the user',
                },
                <String, Object?>{
                  'status': 'in_progress',
                  'title': 'Edit hello.txt in workspace',
                },
                <String, Object?>{
                  'status': 'pending',
                  'title': 'Verify edit and write walkthrough',
                },
              ],
            },
          ),
          now: t0,
          nextEntryId: nextId,
        ).state;

        expect(state.entries, isEmpty);
        expect(state.plan, hasLength(3));
        expect(state.plan[0].content, equals('Say hello to the user'));
        expect(state.plan[0].status, equals('completed'));
        expect(state.plan[1].status, equals('in_progress'));
        expect(state.plan[2].status, equals('pending'));
        expect(state.planProgress.completed, equals(1));
        expect(state.planProgress.inProgress, equals(1));
        expect(state.planProgress.total, equals(3));
      },
    );
  });

  group('AgentStateEventBus', () {
    test(
      'coalesces duplicate consecutive states per session and serializes JSON',
      () async {
        final bus = AgentStateEventBus();
        final emitted = <AgentStateEvent>[];
        final sub = bus.events.listen(emitted.add);
        final t0 = DateTime.utc(2026, 12, 5, 10, 0, 0);

        bus.publish(
          AgentStateEvent(
            sessionId: 's1',
            agentId: 'agy',
            state: AgentActivityState.talking,
            timestamp: t0,
          ),
        );
        bus.publish(
          AgentStateEvent(
            sessionId: 's1',
            agentId: 'agy',
            state: AgentActivityState.talking,
            timestamp: t0.add(const Duration(milliseconds: 50)),
          ),
        );
        bus.publish(
          AgentStateEvent(
            sessionId: 's2',
            agentId: 'agy',
            state: AgentActivityState.needsPermission,
            timestamp: t0.add(const Duration(milliseconds: 100)),
            detail: 'Run flutter test',
          ),
        );

        await Future<void>.delayed(Duration.zero);

        expect(emitted, hasLength(2));
        expect(emitted[0].state, equals(AgentActivityState.talking));
        expect(emitted[1].state, equals(AgentActivityState.needsPermission));
        expect(emitted[1].toJson()['state'], equals('needs_permission'));
        expect(
          bus.latestForSession('s1')?.state,
          equals(AgentActivityState.talking),
        );
        expect(bus.latest?.sessionId, equals('s2'));

        await sub.cancel();
        await bus.dispose();
      },
    );
  });
}
