import 'dart:async';
import 'dart:io';

import 'package:acp/acp.dart';
import 'package:test/test.dart';

void main() {
  final bindings = AcpdFfiBindings.tryOpen();

  group('Rust acpd-ffi dual-surface integration', () {
    test('loads protocol version and parses declarative provider YAML manifests', () {
      if (bindings == null) {
        markTestSkipped('acpd_ffi shared library not built/found on this machine');
        return;
      }
      final runtime = AcpdFfiRuntime.tryCreate();
      expect(runtime, isNotNull);
      addTearDown(runtime!.dispose);

      expect(runtime.protocolVersion, 1);

      const sampleYaml = '''
schema_version: 1
id: agy
name: Antigravity
provider_kind: antigravity
is_built_in: true
launch:
  command: agy
  args: [acp]
''';
      final manifest = runtime.parseProviderManifestYaml(sampleYaml);
      expect(manifest['id'], 'agy');
      expect(manifest['name'], 'Antigravity');
      expect(manifest['provider_kind'], 'antigravity');
    });

    test(
      'Surface 1: AcpClient over Rust acpd-ffi spawns mock ACP subprocess, streams updates, handles permission + Grok question + goal fallback',
      () async {
        if (bindings == null) {
          markTestSkipped('acpd_ffi shared library not built/found on this machine');
          return;
        }

        // Write a tiny self-contained mock ACP agent Dart script to a temp file.
        final tempDir = await Directory.systemTemp.createTemp('acpd_ffi_mock_');
        addTearDown(() => tempDir.delete(recursive: true));
        final scriptFile = File('${tempDir.path}${Platform.pathSeparator}mock_agent.dart');
        await scriptFile.writeAsString(_mockAcpAgentScript);

        final runtime = AcpdFfiRuntime.tryCreate();
        expect(runtime, isNotNull);
        addTearDown(runtime!.dispose);

        final conn = runtime.spawnConnection(
          command: Platform.resolvedExecutable,
          args: <String>[scriptFile.path],
          workingDirectory: tempDir.path,
        );
        expect(conn.pid, greaterThan(0));

        final stderrLines = <String>[];
        final stderrSub = conn.stderrLines.listen(stderrLines.add);
        addTearDown(stderrSub.cancel);

        PermissionRequest? seenPermission;
        ElicitationRequest? seenQuestion;
        final client = AcpClient(
          peer: conn.peer,
          onPermissionRequest: (req) async {
            seenPermission = req;
            return const PermissionSelected('allow_once');
          },
          onElicitationRequest: (req) async {
            seenQuestion = req;
            return const ElicitationResponse.accept(
              <String, Object?>{'Favorite color?': 'Blue'},
            );
          },
        );
        addTearDown(client.close);

        final updates = <SessionUpdateEvent>[];
        final updateSub = client.updates.listen(updates.add);
        addTearDown(updateSub.cancel);

        final wireLogs = <AcpWireLogEntry>[];
        final wireSub = client.wireLogs.listen(wireLogs.add);
        addTearDown(wireSub.cancel);

        // 1. initialize
        final init = await client.initialize(
          clientInfo: const ClientInfo(name: 'polyglot-test', version: '1.0.0'),
        );
        expect(init.protocolVersion, 1);
        expect(init.agentInfo?.name, 'MockRustFfiAgent');

        // 2. session/new
        final sess = await client.newSession(cwd: tempDir.path);
        expect(sess.sessionId, 'ffi-sess-1');

        // 3. session/prompt (triggers thought, tool call, permission RPC, Grok question RPC, assistant chunks)
        final promptRes = await client.prompt(
          sessionId: sess.sessionId,
          prompt: const [TextContent('Run verification')],
        );
        expect(promptRes.stopReason, StopReason.endTurn);
        expect(seenPermission, isNotNull);
        expect(seenPermission!.options.first.optionId, 'allow_once');
        expect(seenQuestion, isNotNull);
        expect(seenQuestion!.meta?['x.ai/ask_user_question'], true);

        // Wait briefly for stream delivery.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          updates.any((u) => u.update is AgentThoughtChunkUpdate),
          isTrue,
        );
        final msgText = updates
            .map((u) => u.update)
            .whereType<AgentMessageChunkUpdate>()
            .map((u) => (u.content as TextContent).text)
            .join();
        expect(msgText, 'Verified over Rust FFI! (Blue)');

        // 4. steerPrompt (-32601 graceful fallback) & controlGoal (_session/goal -> _codex/session/goal_control fallback)
        final steered = await client.steerPrompt(
          sessionId: sess.sessionId,
          prompt: const [TextContent('steer')],
        );
        expect(steered, isFalse);

        final goalRes = await client.controlGoal(
          sessionId: sess.sessionId,
          action: 'set',
          objective: 'Ship acpd-ffi',
        );
        expect(goalRes.accepted, isTrue);

        expect(wireLogs.any((w) => w.direction == AcpWireDirection.outgoing), isTrue);
        expect(wireLogs.any((w) => w.direction == AcpWireDirection.incoming), isTrue);
        expect(stderrLines, contains('mock-agent-ready'));

        await client.close();
        final exitCode = await conn.exitCode.timeout(const Duration(seconds: 3));
        expect(exitCode, isA<int>());
      },
    );

    test(
      'Surface 2: Embedded Node/Hub Protocol v1 engine pushes ack, inventory, and snapshot over NativeCallable.listener',
      () async {
        if (bindings == null) {
          markTestSkipped('acpd_ffi shared library not built/found on this machine');
          return;
        }
        const agyYaml = '''
schema_version: 1
id: agy
name: Antigravity
provider_kind: antigravity
is_built_in: true
launch:
  command: agy
  args: [acp]
''';
        final runtime = AcpdFfiRuntime.tryCreate(
          nodeId: 'dart-ffi-engine-test',
          nodeName: 'Dart Embedded Engine',
          manifestsYaml: const [agyYaml],
        );
        expect(runtime, isNotNull);
        addTearDown(runtime!.dispose);

        final reg = runtime.getNodeRegisterEnvelope();
        expect(reg['type'], 'node.register');
        final regPayload = reg['payload']! as Map<String, Object?>;
        expect(regPayload['nodeId'], 'dart-ffi-engine-test');
        expect(regPayload['kind'], 'desktop');

        final ackCompleter = Completer<Map<String, Object?>>();
        final snapCompleter = Completer<Map<String, Object?>>();
        final sub = runtime.engineEvents.listen((env) {
          if (env['type'] == 'ack' &&
              env['correlationId'] == 'dart-create-1' &&
              !ackCompleter.isCompleted) {
            ackCompleter.complete(env);
          } else if (env['type'] == 'session.snapshot' &&
              !snapCompleter.isCompleted) {
            snapCompleter.complete(env);
          }
        });
        addTearDown(sub.cancel);

        runtime.sendEngineEnvelope(<String, Object?>{
          'version': 1,
          'id': 'dart-create-1',
          'type': 'session.create',
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'payload': <String, Object?>{
            'workspacePath': Directory.current.path,
            'agentId': 'agy',
            'title': 'Dart FFI Hub Session',
          },
        });

        final ack = await ackCompleter.future.timeout(const Duration(seconds: 5));
        final ackPayload = ack['payload']! as Map<String, Object?>;
        final session = ackPayload['session']! as Map<String, Object?>;
        final sessionId = session['id']! as String;
        expect(session['title'], 'Dart FFI Hub Session');

        runtime.sendEngineEnvelope(<String, Object?>{
          'version': 1,
          'id': 'dart-sub-1',
          'type': 'session.subscribe',
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'payload': <String, Object?>{'sessionId': sessionId},
        });

        final snap = await snapCompleter.future.timeout(const Duration(seconds: 5));
        final snapPayload = snap['payload']! as Map<String, Object?>;
        final header = snapPayload['header']! as Map<String, Object?>;
        expect(header['id'], sessionId);
      },
    );
  });
}

const String _mockAcpAgentScript = r'''
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  stderr.writeln('mock-agent-ready');
  final pendingReplies = <Object, Completer<Map<String, Object?>>>{};

  void send(Map<String, Object?> obj) {
    stdout.writeln(jsonEncode(obj));
  }

  final sub = stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) async {
        if (line.trim().isEmpty) return;
        final msg = jsonDecode(line) as Map<String, Object?>;
        final method = msg['method'] as String?;
        final id = msg['id'];

        if (method == null && id != null) {
          final c = pendingReplies.remove(id);
          c?.complete(msg);
          return;
        }

        switch (method) {
          case 'initialize':
            send({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'protocolVersion': 1,
                'agentCapabilities': {'loadSession': true},
                'agentInfo': {'name': 'MockRustFfiAgent', 'version': '0.1.0'},
              },
            });
          case 'session/new':
            send({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'sessionId': 'ffi-sess-1'},
            });
          case 'session/prompt':
            send({
              'jsonrpc': '2.0',
              'method': 'session/update',
              'params': {
                'sessionId': 'ffi-sess-1',
                'update': {
                  'sessionUpdate': 'agent_thought_chunk',
                  'content': {'type': 'text', 'text': 'Checking via Rust FFI'},
                },
              },
            });

            // Request permission from client.
            final permWaiter = Completer<Map<String, Object?>>();
            pendingReplies[501] = permWaiter;
            send({
              'jsonrpc': '2.0',
              'id': 501,
              'method': 'session/request_permission',
              'params': {
                'sessionId': 'ffi-sess-1',
                'toolCall': {'toolCallId': 'tc-1', 'title': 'Check', 'kind': 'read'},
                'options': [
                  {'optionId': 'allow_once', 'name': 'Allow', 'kind': 'allow_once'},
                ],
              },
            });
            await permWaiter.future;

            // Request Grok ask_user_question from client.
            final qWaiter = Completer<Map<String, Object?>>();
            pendingReplies[502] = qWaiter;
            send({
              'jsonrpc': '2.0',
              'id': 502,
              'method': '_x.ai/ask_user_question',
              'params': {
                'sessionId': 'ffi-sess-1',
                'toolCallId': 'tc-q-1',
                'questions': [
                  {
                    'question': 'Favorite color?',
                    'options': [{'label': 'Red'}, {'label': 'Blue'}],
                    'multiSelect': false,
                  },
                ],
              },
            });
            final qResp = await qWaiter.future;
            final qRes = qResp['result'] as Map<String, Object?>?;
            final answers = qRes?['answers'] as Map<String, Object?>?;
            final color = answers?['Favorite color?'] ?? 'unknown';

            send({
              'jsonrpc': '2.0',
              'method': 'session/update',
              'params': {
                'sessionId': 'ffi-sess-1',
                'update': {
                  'sessionUpdate': 'agent_message_chunk',
                  'content': {'type': 'text', 'text': 'Verified over Rust FFI! ($color)'},
                },
              },
            });
            send({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'stopReason': 'end_turn'},
            });
          case 'session/steer':
            send({
              'jsonrpc': '2.0',
              'id': id,
              'error': {'code': -32601, 'message': 'Method not found'},
            });
          case '_session/goal':
            send({
              'jsonrpc': '2.0',
              'id': id,
              'error': {'code': -32601, 'message': 'Method not found'},
            });
          case '_codex/session/goal_control':
            send({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'status': 'active', 'objective': 'Ship acpd-ffi'},
            });
          default:
            if (id != null) {
              send({
                'jsonrpc': '2.0',
                'id': id,
                'result': <String, Object?>{},
              });
            }
        }
      });
  await sub.asFuture<void>();
}
''';
