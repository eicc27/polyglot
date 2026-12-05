import 'dart:convert';
import 'dart:io';

import 'package:acp/acp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:polyglot/agents/agent_adapter.dart';
import 'package:polyglot/agents/agent_detector.dart';
import 'package:polyglot/agents/agent_profile.dart';
import 'package:polyglot/agents/agent_registry.dart';
import 'package:polyglot/agents/composer_attachment.dart';
import 'package:polyglot/infra/json_store.dart';
import 'package:polyglot/infra/polyglot_db.dart';
import 'package:polyglot/infra/process_runner.dart';
import 'package:polyglot/services/app_settings.dart';

final class _StubProcessRunner implements ProcessRunner {
  _StubProcessRunner({this.foundExecutables = const {}});

  final Map<String, String> foundExecutables;

  @override
  Future<String?> findExecutable(
    String command, {
    List<String> extraSearchPaths = const [],
  }) async => foundExecutables[command];

  @override
  Future<CommandOutput> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    Duration? timeout,
  }) async => const CommandOutput(exitCode: 0, stdout: '1.5.25', stderr: '');

  @override
  Future<ManagedProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw UnimplementedError();
}

void main() {
  group('AgentAdapter unification', () {
    test(
      'maps Antigravity and Codex heterogeneous configOptions into canonical slots',
      () {
        const codexOptions = [
          ConfigOption(
            id: 'model',
            name: 'Model',
            category: 'model',
            type: 'select',
            currentValue: '6.2-astra',
            options: [ConfigOptionChoice(value: '6.2-astra', name: '6.2 Astra')],
          ),
          ConfigOption(
            id: 'reasoning_effort',
            name: 'Reasoning Effort',
            category: 'thought_level',
            type: 'select',
            currentValue: 'xhigh',
            options: [
              ConfigOptionChoice(value: 'low', name: 'Low'),
              ConfigOptionChoice(value: 'medium', name: 'Medium'),
              ConfigOptionChoice(value: 'high', name: 'High'),
              ConfigOptionChoice(value: 'xhigh', name: 'Xhigh'),
              ConfigOptionChoice(value: 'max', name: 'Max'),
              ConfigOptionChoice(value: 'ultra', name: 'Ultra'),
            ],
          ),
          ConfigOption(
            id: 'fast-mode',
            name: 'Fast Mode',
            category: 'speed',
            type: 'select',
            currentValue: 'on',
            options: [
              ConfigOptionChoice(value: 'off', name: 'Off'),
              ConfigOptionChoice(value: 'on', name: 'On'),
            ],
          ),
          ConfigOption(
            id: 'mode',
            name: 'Mode',
            category: 'mode',
            type: 'select',
            currentValue: 'auto-review',
            options: [
              ConfigOptionChoice(value: 'auto-review', name: 'Auto review'),
            ],
          ),
          ConfigOption(
            id: 'collaboration_mode',
            name: 'Collaboration Mode',
            category: 'collaboration_mode',
            type: 'select',
            currentValue: 'plan',
            options: [
              ConfigOptionChoice(value: 'default', name: 'Default'),
              ConfigOptionChoice(value: 'plan', name: 'Plan'),
            ],
          ),
        ];

        expect(
          AgentAdapter.findOptionForSlot(codexOptions, AgentConfigSlot.model)?.id,
          equals('model'),
        );
        expect(
          AgentAdapter.findOptionForSlot(
            codexOptions,
            AgentConfigSlot.thoughtLevel,
          )?.options,
          hasLength(6),
        );
        expect(
          AgentAdapter.findOptionForSlot(codexOptions, AgentConfigSlot.speed)
              ?.currentValue,
          equals('on'),
        );
        expect(
          AgentAdapter.findOptionForSlot(
            codexOptions,
            AgentConfigSlot.collaborationMode,
          )?.currentValue,
          equals('plan'),
        );
      },
    );

    test(
      'extracts Antigravity _meta.antigravity.tier.name symmetrically',
      () {
        final session = SessionNewResult.fromJson({
          'sessionId': 'agy-1',
          '_meta': {
            'antigravity': {
              'tier': {'id': 'g1-ultra-tier', 'name': 'Google AI Ultra'},
            },
          },
        });
        expect(session.tierName, equals('Google AI Ultra'));
        final adapter = AntigravityAgentAdapter(AgentPresets.agy());
        expect(
          adapter.extractTierLabel(sessionResult: session),
          equals('Google AI Ultra'),
        );
      },
    );

    test(
      'CodexAgentAdapter reads local ~/.codex/auth.json JWT plan tier cleanly',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('polyglot_codex_');
        try {
          final codexDir = Directory(p.join(tempDir.path, '.codex'))
            ..createSync(recursive: true);
          final payloadB64 = base64Url.encode(
            utf8.encode(
              jsonEncode({
                'https://api.openai.com/auth': {'chatgpt_plan_type': 'plus'},
              }),
            ),
          );
          final fakeJwt = 'eyJhbGciOiJub25lIn0.$payloadB64.sig';
          File(p.join(codexDir.path, 'auth.json')).writeAsStringSync(
            jsonEncode({
              'auth_mode': 'chatgpt',
              'tokens': {'id_token': fakeJwt},
            }),
          );

          final adapter = CodexAgentAdapter(
            AgentPresets.codex(),
            environment: {'USERPROFILE': tempDir.path, 'HOME': tempDir.path},
          );
          final det = await adapter.detect(
            _StubProcessRunner(foundExecutables: {'npx': r'C:\nodejs\npx.cmd'}),
          );
          expect(det.installed, isTrue);
          expect(det.authStatus, equals(AgentAuthStatus.signedIn));
          expect(det.tierLabel, equals('ChatGPT Plus'));
        } finally {
          await tempDir.delete(recursive: true);
        }
      },
    );

    test(
      'buildPromptBlocks encodes file resource_link and base64 image blocks',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('polyglot_att_');
        try {
          final imgFile = File(p.join(tempDir.path, 'shot.png'))
            ..writeAsBytesSync(const [137, 80, 78, 71, 13, 10, 26, 10]);
          final codeFile = File(p.join(tempDir.path, 'main.dart'))
            ..writeAsStringSync('void main() {}');

          final adapter = AntigravityAgentAdapter(AgentPresets.agy());
          final blocks = await adapter.buildPromptBlocks(
            text: 'Inspect this screenshot and file',
            capabilities: const PromptCapabilities(
              image: true,
              embeddedContext: true,
            ),
            attachments: [
              ComposerAttachment(
                id: 'a1',
                kind: ComposerAttachmentKind.file,
                path: codeFile.path,
                displayName: 'main.dart',
              ),
              ComposerAttachment(
                id: 'a2',
                kind: ComposerAttachmentKind.image,
                path: imgFile.path,
                displayName: 'shot.png',
                mimeType: 'image/png',
              ),
            ],
          );

          expect(blocks, hasLength(3));
          expect(blocks[0], isA<TextContent>());
          expect(blocks[1], isA<EmbeddedResourceContent>());
          expect(blocks[2], isA<ImageContent>());
          final imgBlock = blocks[2] as ImageContent;
          expect(imgBlock.mimeType, equals('image/png'));
          expect(base64Decode(imgBlock.data), equals([137, 80, 78, 71, 13, 10, 26, 10]));
        } finally {
          await tempDir.delete(recursive: true);
        }
      },
    );

    test(
      'AgentRegistry defaults strictly to Antigravity + Codex (no Gemini CLI) and persists Custom ACP',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('polyglot_reg_');
        final db = PolyglotDatabase.inMemory();
        try {
          final settings = SettingsService(
            store: JsonStore(filePath: p.join(tempDir.path, 'settings.json')),
          );
          final registry = AgentRegistry(
            processRunner: _StubProcessRunner(),
            settingsService: settings,
            database: db,
          );

          expect(
            registry.adapters.map((a) => a.id).toList(),
            equals(['agy', 'codex']),
          );
          expect(registry.defaultAgentId, equals('agy'));

          await registry.upsertCustomProfile(
            const AgentProfile(
              id: 'custom-opencode',
              name: 'OpenCode',
              command: 'opencode',
              args: ['acp'],
              providerKind: AgentProviderKind.custom,
              isBuiltIn: false,
            ),
          );
          expect(registry.adapters, hasLength(3));
          expect(db.loadCustomAgentProfiles(), hasLength(1));

          await registry.removeCustomProfile('custom-opencode');
          expect(registry.adapters, hasLength(2));
          expect(db.loadCustomAgentProfiles(), isEmpty);

          registry.dispose();
          settings.dispose();
        } finally {
          db.close();
          await tempDir.delete(recursive: true);
        }
      },
    );
  });
}
