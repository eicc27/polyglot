import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp/acp.dart';
import 'package:test/test.dart';

void main() {
  group('Recorded agy ACP NDJSON fixture', () {
    late List<String> fixtureLines;

    setUpAll(() {
      final file = File('test/fixtures/agy_session.ndjson');
      fixtureLines = file
          .readAsLinesSync()
          .where((line) => line.trim().isNotEmpty)
          .toList(growable: false);
    });

    test(
      'parses full recorded initialize, session/new, updates, and prompt',
      () async {
        final incoming = StreamController<String>();
        final outgoing = <Map<String, Object?>>[];
        final peer = JsonRpcPeer(
          incomingLines: incoming.stream,
          writeLine: (line) => outgoing.add(
            (jsonDecode(line) as Map<Object?, Object?>).cast<String, Object?>(),
          ),
        );
        final client = AcpClient(peer: peer);
        final updates = <SessionUpdateEvent>[];
        final updateSub = client.updates.listen(updates.add);

        // Replay initialize (id 1)
        final initFuture = client.initialize(
          clientInfo: const ClientInfo(name: 'polyglot', version: '0.1.0'),
        );
        incoming.add(fixtureLines[0]);
        final init = await initFuture;

        expect(init.protocolVersion, equals(1));
        expect(init.agentInfo?.name, equals('Antigravity ACP Server'));
        expect(init.agentInfo?.version, equals('1.5.25'));
        expect(init.agentCapabilities.loadSession, isTrue);
        expect(init.agentCapabilities.promptCapabilities.image, isTrue);
        expect(init.agentCapabilities.sessionCapabilities.resume, isTrue);
        expect(init.authMethods.map((m) => m.id), contains('oauth-personal'));
        // Verify ADR 0002: no fs or terminal client capabilities advertised.
        final initParams = outgoing.first['params']! as Map<Object?, Object?>;
        expect(initParams['clientCapabilities'], equals(<String, Object?>{}));

        // Replay session/new (id 2)
        final sessionFuture = client.newSession(cwd: '/workspace/polyglot');
        incoming.add(fixtureLines[1]);
        final session = await sessionFuture;

        expect(
          session.sessionId,
          equals('e83da18e-1b03-4ce8-97bf-068da5415124'),
        );
        expect(session.models?.currentModelId, equals('gemini-4-neon-high'));
        expect(session.models?.availableModels, hasLength(2));
        expect(session.modes?.currentModeId, equals('default'));
        expect(session.configOptions, hasLength(3));
        expect(session.configOptions.first.category, equals('model'));
        expect(
          session.configOptions.first.currentLabel,
          equals('Gemini 4 Neon'),
        );

        // Replay session/prompt (id 3) with all streamed updates
        final promptFuture = client.prompt(
          sessionId: session.sessionId,
          prompt: const [TextContent('Read README.md')],
        );
        for (var i = 2; i <= 14; i++) {
          incoming.add(fixtureLines[i]);
        }
        final promptResult = await promptFuture;

        expect(promptResult.stopReason, equals(StopReason.endTurn));
        expect(promptResult.usage?.totalTokens, equals(30981));
        expect(promptResult.usage?.thoughtTokens, equals(79));

        // Give microtasks a tick to flush broadcast stream listeners.
        await Future<void>.delayed(Duration.zero);

        expect(updates, hasLength(12));
        expect(updates[0].update, isA<AvailableCommandsUpdate>());
        expect(
          (updates[0].update as AvailableCommandsUpdate).commands.map(
            (c) => c.name,
          ),
          equals(['goal', 'compact', 'plan']),
        );
        expect(updates[1].update, isA<UsageUpdate>());
        expect(updates[2].update, isA<SessionInfoUpdate>());
        expect(
          (updates[2].update as SessionInfoUpdate).title,
          equals('Read README.md First Heading'),
        );
        expect(updates[3].update, isA<AgentThoughtChunkUpdate>());
        expect(
          ((updates[3].update as AgentThoughtChunkUpdate).content
                  as TextContent)
              .text,
          equals('Let me read README.md first.'),
        );

        final toolStart = updates[4].update as ToolCallStartUpdate;
        expect(toolStart.toolCallId, equals('call_57770969653891953'));
        expect(toolStart.status, equals(ToolCallStatus.inProgress));
        expect(toolStart.kind, equals('read'));
        expect(
          toolStart.locations.single.path,
          equals('/workspace/polyglot/README.md'),
        );

        final toolPatch = updates[5].update as ToolCallPatchUpdate;
        expect(toolPatch.status, equals(ToolCallStatus.completed));
        expect(toolPatch.content, hasLength(1));
        final firstBlock =
            (toolPatch.content!.single as ToolCallBlockContent).block;
        expect((firstBlock as TextContent).text, equals('1: # Polyglot'));

        final msg1 =
            (updates[6].update as AgentMessageChunkUpdate).content
                as TextContent;
        final msg2 =
            (updates[7].update as AgentMessageChunkUpdate).content
                as TextContent;
        expect(
          '${msg1.text}${msg2.text}',
          equals('The heading is `# Polyglot`.'),
        );

        final cfgUpdate = updates[9].update as ConfigOptionUpdate;
        expect(
          cfgUpdate.configOptions.single.currentValue,
          equals('gemini-4-carbon'),
        );

        final planUpdate = updates[10].update as PlanUpdate;
        expect(planUpdate.entries, hasLength(2));
        expect(planUpdate.entries.first.status, equals('completed'));

        final unknown = updates[11].update as UnknownSessionUpdate;
        expect(unknown.kind, equals('future_agent_update'));

        // Replay cancelled prompt (id 4)
        final cancelPromptFuture = client.prompt(
          sessionId: session.sessionId,
          prompt: const [TextContent('Count to 500')],
        );
        client.cancel(sessionId: session.sessionId);
        incoming.add(fixtureLines[15]);
        final cancelled = await cancelPromptFuture;
        expect(cancelled.stopReason, equals(StopReason.cancelled));
        expect(outgoing.last['method'], equals('session/cancel'));
        expect(outgoing.last.containsKey('id'), isFalse);

        await updateSub.cancel();
        await client.close();
        await incoming.close();
      },
    );
  });

  group('AcpClient bidirectional JSON-RPC contract', () {
    test('handles incoming session/request_permission and replies with selected option', () async {
      final incoming = StreamController<String>();
      final outgoing = <Map<String, Object?>>[];
      final client = AcpClient(
        peer: JsonRpcPeer(
          incomingLines: incoming.stream,
          writeLine: (line) => outgoing.add(
            (jsonDecode(line) as Map<Object?, Object?>).cast<String, Object?>(),
          ),
        ),
        onPermissionRequest: (request) async {
          expect(request.sessionId, equals('sess-1'));
          expect(request.title, equals('Edit app/lib/main.dart'));
          expect(request.options, hasLength(2));
          return PermissionSelected(request.options.first.optionId);
        },
      );

      incoming.add(
        jsonEncode(<String, Object?>{
          'jsonrpc': '2.0',
          'id': 'perm-42',
          'method': 'session/request_permission',
          'params': <String, Object?>{
            'sessionId': 'sess-1',
            'toolCall': <String, Object?>{
              'toolCallId': 'call_1',
              'title': 'Edit app/lib/main.dart',
              'kind': 'edit',
            },
            'options': <Object?>[
              <String, Object?>{
                'optionId': 'allow-once',
                'name': 'Allow once',
                'kind': 'allow_once',
              },
              <String, Object?>{
                'optionId': 'reject-once',
                'name': 'Reject',
                'kind': 'reject_once',
              },
            ],
          },
        }),
      );

      await Future<void>.delayed(Duration.zero);

      expect(outgoing, hasLength(1));
      expect(outgoing.single['id'], equals('perm-42'));
      expect(
        outgoing.single['result'],
        equals(<String, Object?>{
          'outcome': <String, Object?>{
            'outcome': 'selected',
            'optionId': 'allow-once',
          },
        }),
      );

      await client.close();
      await incoming.close();
    });

    test('propagates JSON-RPC auth error with isAuthRequired = true', () async {
      final incoming = StreamController<String>();
      final client = AcpClient(
        peer: JsonRpcPeer(incomingLines: incoming.stream, writeLine: (_) {}),
      );

      final future = client.newSession(cwd: '/tmp');
      incoming.add(
        jsonEncode(<String, Object?>{
          'jsonrpc': '2.0',
          'id': 1,
          'error': <String, Object?>{
            'code': AcpErrorCodes.authRequired,
            'message': 'Authentication required',
          },
        }),
      );

      await expectLater(
        future,
        throwsA(
          isA<AcpRpcException>()
              .having((e) => e.error.code, 'code', AcpErrorCodes.authRequired)
              .having((e) => e.isAuthRequired, 'isAuthRequired', isTrue),
        ),
      );

      await client.close();
      await incoming.close();
    });

    test('handles setConfigOption and logs raw wire frames', () async {
      final incoming = StreamController<String>();
      final client = AcpClient(
        peer: JsonRpcPeer(incomingLines: incoming.stream, writeLine: (_) {}),
      );
      final wireLogs = <AcpWireLogEntry>[];
      final logSub = client.wireLogs.listen(wireLogs.add);

      final future = client.setConfigOption(
        sessionId: 'sess-1',
        configId: 'model',
        value: 'gemini-4-carbon',
      );
      incoming.add(
        jsonEncode(<String, Object?>{
          'jsonrpc': '2.0',
          'id': 1,
          'result': <String, Object?>{
            'configOptions': <Object?>[
              <String, Object?>{
                'id': 'model',
                'name': 'Model',
                'category': 'model',
                'type': 'select',
                'currentValue': 'gemini-4-carbon',
                'options': <Object?>[
                  <String, Object?>{
                    'value': 'gemini-4-carbon',
                    'name': 'Gemini 4 Carbon',
                  },
                ],
              },
            ],
          },
        }),
      );

      final result = await future;
      expect(
        result.configOptions.single.currentValue,
        equals('gemini-4-carbon'),
      );
      expect(
        wireLogs.map((l) => l.direction),
        equals([AcpWireDirection.outgoing, AcpWireDirection.incoming]),
      );

      await logSub.cancel();
      await client.close();
      await incoming.close();
    });

    test(
      'fails pending requests cleanly when stream closes unexpectedly',
      () async {
        final incoming = StreamController<String>();
        final client = AcpClient(
          peer: JsonRpcPeer(incomingLines: incoming.stream, writeLine: (_) {}),
        );

        final future = client.initialize();
        await incoming.close();

        await expectLater(future, throwsA(isA<AcpTransportException>()));
        await client.close();
      },
    );
  });
}
