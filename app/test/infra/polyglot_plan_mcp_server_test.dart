import 'dart:convert';
import 'dart:io';

import 'package:acp/acp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polyglot/infra/polyglot_plan_mcp_server.dart';
import 'package:polyglot/session/session_reducer.dart';
import 'package:polyglot/session/transcript_models.dart';

void main() {
  group('PolyglotPlanMcpServer', () {
    late PolyglotPlanMcpServer server;
    late HttpClient client;

    setUp(() async {
      server = PolyglotPlanMcpServer();
      await server.ensureStarted();
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await server.close();
    });

    Future<(int, String)> postRpc(
      String url, {
      String? authHeader,
      required Map<String, Object?> body,
    }) async {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      if (authHeader != null) {
        req.headers.set(HttpHeaders.authorizationHeader, authHeader);
      }
      req.write(jsonEncode(body));
      final resp = await req.close();
      final text = await utf8.decoder.bind(resp).join();
      return (resp.statusCode, text);
    }

    test(
      'enforces Bearer auth, serves initialize + tools/list, and routes update_plan strictly to session',
      () async {
        final received = <List<PlanEntry>>[];
        server.registerSession('sess-codex-1', received.add);

        final cfg = server.mcpServerConfigForSession('sess-codex-1')!;
        final url = cfg['url']! as String;
        final headers = (cfg['headers']! as List).cast<Map<String, Object?>>();
        final authHeader = headers.first['value']! as String;

        // 1. Missing/wrong Bearer token rejected with 401
        final (unauthCode, _) = await postRpc(
          url,
          body: const {'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'},
        );
        expect(unauthCode, equals(HttpStatus.unauthorized));

        // 2. Initialize + tools/list succeed with Bearer token
        final (initCode, initText) = await postRpc(
          url,
          authHeader: authHeader,
          body: const {
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'initialize',
            'params': {'protocolVersion': '2025-06-18'},
          },
        );
        expect(initCode, equals(HttpStatus.ok));
        expect(jsonDecode(initText)['result']['serverInfo']['name'], 'polyglot_plan');

        final (listCode, listText) = await postRpc(
          url,
          authHeader: authHeader,
          body: const {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'},
        );
        expect(listCode, equals(HttpStatus.ok));
        final tools = jsonDecode(listText)['result']['tools'] as List<Object?>;
        expect(tools, hasLength(1));
        expect((tools.single as Map)['name'], equals('update_plan'));
        expect(
          ((tools.single as Map)['annotations'] as Map)['readOnlyHint'],
          isTrue,
        );

        // 3. Valid tools/call routes cleanly to the session callback
        final (callCode, callText) = await postRpc(
          url,
          authHeader: authHeader,
          body: const {
            'jsonrpc': '2.0',
            'id': 3,
            'method': 'tools/call',
            'params': {
              'name': 'update_plan',
              'arguments': {
                'steps': [
                  {'title': 'Inspect protocol', 'status': 'completed'},
                  {'title': 'Wire MCP server', 'status': 'in_progress'},
                  {'title': 'Verify live Codex', 'status': 'pending'},
                ],
              },
            },
          },
        );
        expect(callCode, equals(HttpStatus.ok));
        expect(jsonDecode(callText)['result']['isError'], isFalse);
        expect(received, hasLength(1));
        expect(received.single.map((e) => '${e.status}:${e.content}'), [
          'completed:Inspect protocol',
          'in_progress:Wire MCP server',
          'pending:Verify live Codex',
        ]);

        // 4. Malformed arguments return isError: true without corrupting state
        final (badCode, badText) = await postRpc(
          url,
          authHeader: authHeader,
          body: const {
            'jsonrpc': '2.0',
            'id': 4,
            'method': 'tools/call',
            'params': {'name': 'update_plan', 'arguments': {'steps': 'oops'}},
          },
        );
        expect(badCode, equals(HttpStatus.ok));
        expect(jsonDecode(badText)['result']['isError'], isTrue);
        expect(received, hasLength(1));
      },
    );
  });

  group('Strict Plan-Mode Markdown & Codex Tool Suppression', () {
    test(
      'extractStrictPlanStepsFromMarkdown parses ## Steps and fenced polyglot-steps while rejecting free prose',
      () {
        // Free-form prose with random numbered lists MUST NOT be guessed!
        const unstructured = '''
Here are 2 things I noticed:
1. File A is large
2. File B uses SQLite
''';
        expect(
          SessionReducer.extractStrictPlanStepsFromMarkdown(unstructured),
          isNull,
        );

        // Strict ## Steps heading parses cleanly
        const withHeading = '''
### Summary
Add live plan tracking for Codex.

## Steps
1. Bind local loopback HTTP MCP server
2. Pass systemPrompt append protocol to Codex
3. Verify live plan updates in UI

## Assumptions
- Local loopback is reachable
''';
        final steps = SessionReducer.extractStrictPlanStepsFromMarkdown(
          withHeading,
        );
        expect(steps, isNotNull);
        expect(steps!.map((s) => s.content), [
          'Bind local loopback HTTP MCP server',
          'Pass systemPrompt append protocol to Codex',
          'Verify live plan updates in UI',
        ]);

        // Strict fenced ```polyglot-steps JSON parses with exact statuses
        const withFence = '''
```polyglot-steps
[
  {"title": "Check schema", "status": "completed"},
  {"title": "Write tests", "status": "in_progress"}
]
```
''';
        final fencedSteps = SessionReducer.extractStrictPlanStepsFromMarkdown(
          withFence,
        );
        expect(fencedSteps, hasLength(2));
        expect(fencedSteps![0].status, 'completed');
        expect(fencedSteps[1].status, 'in_progress');
      },
    );

    test(
      'SessionReducer suppresses polyglot_plan MCP tool & its Guardian Review while updating state.plan',
      () {
        final t0 = DateTime.utc(2026, 12, 6, 3, 30, 0);
        var state = const SessionSnapshot(
          id: 's-codex',
          agentProfileId: 'codex',
          workspacePath: r'C:\workspace\polyglot',
          acpSessionId: 'acp-codex',
        );

        const mcpTool = ToolCallStartUpdate(
          toolCallId: 'exec-plan-1',
          title: 'polyglot_plan: update_plan',
          kind: 'execute',
          status: ToolCallStatus.inProgress,
          rawInput: {
            'server': 'polyglot_plan',
            'tool': 'update_plan',
            'arguments': {
              'steps': [
                {'title': 'Inspect workspace', 'status': 'completed'},
                {'title': 'Apply fix', 'status': 'in_progress'},
              ],
            },
          },
        );
        expect(SessionReducer.isInternalPlanToolCall(mcpTool), isTrue);

        state = SessionReducer.reduceUpdate(
          state,
          mcpTool,
          now: t0,
          nextEntryId: () => 'e1',
        ).state;
        expect(state.entries, isEmpty);
        expect(state.plan, hasLength(2));
        expect(state.planProgress.completed, equals(1));

        const guardian = ToolCallStartUpdate(
          toolCallId: 'guardian_assessment:g1',
          title: 'Guardian Review',
          kind: 'think',
          status: ToolCallStatus.inProgress,
          rawInput: {
            'action': {
              'type': 'mcpToolCall',
              'server': 'polyglot_plan',
              'toolName': 'update_plan',
            },
          },
        );
        expect(SessionReducer.isInternalPlanToolCall(guardian), isTrue);
        state = SessionReducer.reduceUpdate(
          state,
          guardian,
          now: t0.add(const Duration(seconds: 1)),
          nextEntryId: () => 'e2',
        ).state;
        expect(state.entries, isEmpty);

        // And plan-review permission fallback populates plan when empty
        const emptyState = SessionSnapshot(
          id: 's-plan-perm',
          agentProfileId: 'codex',
          workspacePath: r'C:\workspace\polyglot',
          acpSessionId: 'acp-codex-2',
        );
        final permState = SessionReducer.setPendingPermission(
          emptyState,
          request: const PermissionRequest(
            sessionId: 'acp-codex-2',
            toolCall: {
              'toolCallId': 'plan-review:1',
              'kind': 'switch_mode',
              'title': 'Implement this plan?',
              'rawInput': {
                'plan': '## Steps\n1. Add theme\n2. Run tests\n',
              },
            },
            options: [
              PermissionOption(
                optionId: 'implement_plan',
                name: 'Yes, implement this plan',
                kind: 'allow_once',
              ),
            ],
          ),
          now: t0,
        ).state;
        expect(permState.plan, hasLength(2));
        expect(permState.plan.first.content, equals('Add theme'));
      },
    );
  });
}
