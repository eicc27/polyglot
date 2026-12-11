import 'dart:async';
import 'dart:io';

import 'package:acp/acp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polyglot/agents/agent_connection.dart';
import 'package:polyglot/agents/agent_detector.dart';
import 'package:polyglot/agents/agent_profile.dart';
import 'package:polyglot/infra/log_buffer.dart';
import 'package:polyglot/infra/process_runner.dart';
import 'package:polyglot/services/acpd_ffi_service.dart';

void main() {
  final nativeBindings = AcpdFfiBindings.tryOpen();

  group('Flutter AgentConnection & AcpdFfiService Rust FFI wiring', () {
    test(
      'AgentConnection.connect uses Rust acpd-ffi over IoProcessRunner and executes full ACP lifecycle',
      () async {
        if (nativeBindings == null) {
          markTestSkipped('acpd_ffi shared library not found on this machine');
          return;
        }

        final tempDir = await Directory.systemTemp.createTemp('flutter_acpd_ffi_');
        addTearDown(() => tempDir.delete(recursive: true));
        final mockScript = File(
          '${tempDir.path}${Platform.pathSeparator}mock_acp.dart',
        );
        await mockScript.writeAsString(_mockAgentDart);

        final logBuffer = LogBuffer();
        addTearDown(logBuffer.dispose);

        final ffiService = AcpdFfiService.initialize(
          dataDir: tempDir.path,
          nodeId: 'flutter-test-node',
          nodeName: 'Flutter Test Desktop',
          logBuffer: logBuffer,
          registerAsShared: true,
        );
        addTearDown(ffiService.dispose);
        expect(ffiService.isAvailable, isTrue);
        expect(ffiService.protocolVersion, 1);

        // Locate Dart executable cleanly (under `flutter test`, Platform.resolvedExecutable
        // is `flutter_tester.exe`, whereas `dart` is on PATH / next to flutter).
        const runner = IoProcessRunner();
        final dartExec = await runner.findExecutable('dart');
        expect(dartExec, isNotNull, reason: 'dart executable should be on PATH');

        final profile = AgentProfile(
          id: 'mock-ffi-agent',
          name: 'Mock FFI Agent',
          command: dartExec!,
          args: <String>[mockScript.path],
          providerKind: AgentProviderKind.custom,
          isBuiltIn: false,
        );

        final detection = await const AgentDetector(
          processRunner: runner,
        ).detect(profile, checkAuth: false);
        expect(detection.installed, isTrue);
        expect(detection.resolvedPath, isNotNull);

        final connection = await AgentConnection.connect(
          profile: profile,
          processRunner: runner,
          workingDirectory: tempDir.path,
          logBuffer: logBuffer,
          onPermissionRequest: (_) async => const PermissionSelected('allow_once'),
        );
        addTearDown(connection.disconnect);

        expect(connection.isConnected, isTrue);
        expect(connection.isRustFfiBacked, isTrue);
        expect(connection.agentInfo?.name, 'FlutterFfiMockAgent');

        final sess = await connection.client.newSession(cwd: tempDir.path);
        expect(sess.sessionId, 'flutter-ffi-s1');

        final chunks = <String>[];
        final sub = connection.client.updates.listen((event) {
          final update = event.update;
          if (update is AgentMessageChunkUpdate &&
              update.content is TextContent) {
            chunks.add((update.content as TextContent).text);
          }
        });
        addTearDown(sub.cancel);

        final res = await connection.client.prompt(
          sessionId: sess.sessionId,
          prompt: const [TextContent('Hello Rust FFI')],
        );
        expect(res.stopReason, StopReason.endTurn);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(chunks.join(), 'Hello from Rust acpd-ffi!');

        // Surface 2 check via AcpdFfiService.
        final reg = ffiService.getNodeRegisterEnvelope();
        expect(reg?['type'], 'node.register');
        final ackCompleter = Completer<Map<String, Object?>>();
        final engineSub = ffiService.engineEvents.listen((ev) {
          if (ev['type'] == 'ack' &&
              ev['correlationId'] == 'flutter-create-1' &&
              !ackCompleter.isCompleted) {
            ackCompleter.complete(ev);
          }
        });
        addTearDown(engineSub.cancel);

        expect(
          ffiService.sendEngineEnvelope(<String, Object?>{
            'version': 1,
            'id': 'flutter-create-1',
            'type': 'session.create',
            'timestamp': DateTime.now().toUtc().toIso8601String(),
            'payload': <String, Object?>{
              'workspacePath': tempDir.path,
              'agentId': 'agy',
              'title': 'Flutter Embedded FFI Session',
            },
          }),
          isTrue,
        );
        final ack = await ackCompleter.future.timeout(const Duration(seconds: 5));
        final payload = ack['payload']! as Map<String, Object?>;
        final createdSession = payload['session']! as Map<String, Object?>;
        expect(createdSession['title'], 'Flutter Embedded FFI Session');

        await connection.disconnect();
        expect(connection.isConnected, isFalse);
      },
    );
  });
}

const String _mockAgentDart = r'''
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  void send(Map<String, Object?> obj) => stdout.writeln(jsonEncode(obj));
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.trim().isEmpty) continue;
    final msg = jsonDecode(line) as Map<String, Object?>;
    final method = msg['method'] as String?;
    final id = msg['id'];
    switch (method) {
      case 'initialize':
        send({
          'jsonrpc': '2.0',
          'id': id,
          'result': {
            'protocolVersion': 1,
            'agentCapabilities': {'loadSession': true},
            'agentInfo': {'name': 'FlutterFfiMockAgent', 'version': '1.0.0'},
          },
        });
      case 'session/new':
        send({
          'jsonrpc': '2.0',
          'id': id,
          'result': {'sessionId': 'flutter-ffi-s1'},
        });
      case 'session/prompt':
        send({
          'jsonrpc': '2.0',
          'method': 'session/update',
          'params': {
            'sessionId': 'flutter-ffi-s1',
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'Hello from Rust acpd-ffi!'},
            },
          },
        });
        send({
          'jsonrpc': '2.0',
          'id': id,
          'result': {'stopReason': 'end_turn'},
        });
      default:
        if (id != null) {
          send({'jsonrpc': '2.0', 'id': id, 'result': <String, Object?>{}});
        }
    }
  }
}
''';
