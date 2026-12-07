import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:polyglot/agents/agent_adapter.dart';
import 'package:polyglot/agents/agent_detector.dart';
import 'package:polyglot/agents/agent_profile.dart';
import 'package:polyglot/infra/chromium_profile_importer.dart';
import 'package:polyglot/infra/http_client_factory.dart';
import 'package:polyglot/infra/managed_cdp_browser.dart';
import 'package:polyglot/infra/process_runner.dart';

final class _FakeProcessRunner implements ProcessRunner {
  _FakeProcessRunner({this.resolvedExecutable});

  final String? resolvedExecutable;

  @override
  Future<String?> findExecutable(
    String command, {
    List<String> extraSearchPaths = const <String>[],
  }) async => resolvedExecutable;

  @override
  Future<CommandOutput> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    Duration? timeout,
  }) async => const CommandOutput(exitCode: 0, stdout: '', stderr: '');

  @override
  Future<ManagedProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw UnimplementedError();
}

void main() {
  group('PolyglotHttpClient SOCKS5 proxy guard', () {
    test('falls back to DIRECT when HTTPS_PROXY uses socks5h://', () {
      final directive = PolyglotHttpClient.resolveProxy(
        Uri.parse('https://47.117.138.165/api/v4/projects/steam%2Fqwenwork'),
        environment: const <String, String>{
          'HTTPS_PROXY': 'socks5h://127.0.0.1:17890',
          'HTTP_PROXY': 'socks5h://127.0.0.1:17890',
          'ALL_PROXY': 'socks5h://127.0.0.1:17890',
        },
      );
      expect(directive, 'DIRECT');
    });

    test('preserves valid HTTP proxy and NO_PROXY rules', () {
      final proxied = PolyglotHttpClient.resolveProxy(
        Uri.parse('https://github.com/eicc27/polyglot'),
        environment: const <String, String>{
          'HTTPS_PROXY': 'http://127.0.0.1:7890',
          'NO_PROXY': '47.117.138.165,localhost',
        },
      );
      expect(proxied, 'PROXY 127.0.0.1:7890');

      final bypassed = PolyglotHttpClient.resolveProxy(
        Uri.parse('https://47.117.138.165/steam/qwenwork'),
        environment: const <String, String>{
          'HTTPS_PROXY': 'http://127.0.0.1:7890',
          'NO_PROXY': '47.117.138.165,localhost',
        },
      );
      expect(bypassed, 'DIRECT');
    });

    test('always returns DIRECT for loopback endpoints', () {
      final directive = PolyglotHttpClient.resolveProxy(
        Uri.parse('http://127.0.0.1:9223/json/version'),
        environment: const <String, String>{
          'HTTP_PROXY': 'http://127.0.0.1:7890',
        },
      );
      expect(directive, 'DIRECT');
    });
  });

  group('DesktopShellEnvironment parsing & PATH merging', () {
    test('parses NUL-delimited env output and merges PATH cleanly', () {
      final parsed = DesktopShellEnvironment.parseNullDelimitedEnv(
        'MULERUN_API_KEY=secret123\x00PATH=/opt/homebrew/bin:/Users/me/.local/bin\x00EMPTY=\x00',
      );
      expect(parsed['MULERUN_API_KEY'], 'secret123');
      expect(parsed['PATH'], '/opt/homebrew/bin:/Users/me/.local/bin');

      final merged = DesktopShellEnvironment.mergeWithParent(
        parsed,
        const <String, String>{
          'PATH': '/usr/bin:/bin:/opt/homebrew/bin',
          'EXISTING': 'keep-me',
        },
      );
      expect(merged['MULERUN_API_KEY'], 'secret123');
      expect(merged['EXISTING'], 'keep-me');
      expect(
        merged['PATH'],
        '/opt/homebrew/bin:/Users/me/.local/bin:/usr/bin:/bin',
      );
    });
  });

  group('ChromiumProfileImporter false-positive suppression', () {
    test('skips browser with stray empty directory and no executable', () async {
      final tmp = await Directory.systemTemp.createTemp(
        'polyglot_empty_edge_test_',
      );
      addTearDown(() async {
        if (await tmp.exists()) {
          await tmp.delete(recursive: true);
        }
      });

      final strayEdgeDir = Directory(p.join(tmp.path, 'Microsoft Edge'));
      await Directory(
        p.join(strayEdgeDir.path, 'NativeMessagingHosts'),
      ).create(recursive: true);

      final importer = ChromiumProfileImporter(
        customUserDataDirs: <ChromiumBrowserKind, String>{
          ChromiumBrowserKind.edge: strayEdgeDir.path,
          ChromiumBrowserKind.chrome: p.join(tmp.path, 'MissingChrome'),
        },
        customExecutablePaths: const <ChromiumBrowserKind, String?>{
          ChromiumBrowserKind.edge: null,
          ChromiumBrowserKind.chrome: null,
        },
      );

      final installs = await importer.discoverInstallations();
      expect(installs, isEmpty);
    });
  });

  group('CodexAgentAdapter custom config.toml env_key auth detection', () {
    test('detects signedIn when custom model_provider env_key is set', () async {
      final tmp = await Directory.systemTemp.createTemp(
        'polyglot_codex_custom_provider_',
      );
      addTearDown(() async {
        if (await tmp.exists()) {
          await tmp.delete(recursive: true);
        }
      });

      final codexDir = Directory(p.join(tmp.path, '.codex'));
      await codexDir.create(recursive: true);
      await File(p.join(codexDir.path, 'config.toml')).writeAsString('''
model = "gpt-6.2-sol"
model_provider = "mulerun"

[model_providers.mulerun]
name = "MuleRun"
base_url = "https://llmapi.mulerun.com/v1"
env_key = "MULERUN_API_KEY"
''');

      final env = <String, String>{
        'HOME': tmp.path,
        'USERPROFILE': tmp.path,
        'MULERUN_API_KEY': 'test-token-value',
      };
      final adapter = CodexAgentAdapter(
        AgentPresets.codex(environment: env),
        environment: env,
      );
      final detection = await adapter.detect(
        _FakeProcessRunner(resolvedExecutable: '/usr/local/bin/npx'),
      );
      expect(detection.installed, isTrue);
      expect(detection.authStatus, AgentAuthStatus.signedIn);
      expect(detection.tierLabel, 'MuleRun');
      expect(detection.statusDetail, 'MULERUN_API_KEY configured');
    });

    test('finds cached codex-acp binary inside npm _npx cache', () async {
      final tmp = await Directory.systemTemp.createTemp(
        'polyglot_codex_npx_cache_',
      );
      addTearDown(() async {
        if (await tmp.exists()) {
          await tmp.delete(recursive: true);
        }
      });

      final binName = Platform.isWindows ? 'codex-acp.cmd' : 'codex-acp';
      final env = <String, String>{
        'HOME': tmp.path,
        'USERPROFILE': tmp.path,
        'npm_config_cache': p.join(tmp.path, 'npm-cache'),
      };
      expect(
        CodexAgentAdapter.findCachedCodexAcpBinary(environment: env),
        isNull,
      );
      expect(
        CodexAgentAdapter.needsFirstTimeDownload(environment: env),
        isTrue,
      );

      final cachedBin = File(
        p.join(
          tmp.path,
          'npm-cache',
          '_npx',
          'abc123',
          'node_modules',
          '.bin',
          binName,
        ),
      );
      await cachedBin.parent.create(recursive: true);
      await cachedBin.writeAsString('#!/bin/sh\n');

      final found = CodexAgentAdapter.findCachedCodexAcpBinary(
        environment: env,
      );
      expect(found, cachedBin.path);
      expect(
        CodexAgentAdapter.needsFirstTimeDownload(environment: env),
        isFalse,
      );
    });
  });

  group('ManagedCdpBrowserEngine stale DevToolsActivePort recovery', () {
    test(
      'sends Browser.close and falls back to reusing live orphan endpoint',
      () async {
        final tmp = await Directory.systemTemp.createTemp(
          'polyglot_stale_cdp_profile_',
        );
        addTearDown(() async {
          if (await tmp.exists()) {
            await tmp.delete(recursive: true);
          }
        });

        var browserCloseCount = 0;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() async => server.close(force: true));

        server.listen((HttpRequest req) async {
          if (req.uri.path == '/json/version') {
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode(<String, Object?>{
                'Browser': 'Chrome/158.0',
                'webSocketDebuggerUrl':
                    'ws://127.0.0.1:${server.port}/devtools/browser/orphan',
              }),
            );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/json/list') {
            req.response.headers.contentType = ContentType.json;
            req.response.write('[]');
            await req.response.close();
            return;
          }
          if (req.uri.path == '/devtools/browser/orphan') {
            final ws = await WebSocketTransformer.upgrade(req);
            ws.listen((Object? raw) {
              if (raw is! String) return;
              final msg = jsonDecode(raw) as Map<String, Object?>;
              final method = msg['method'] as String?;
              if (method == 'Browser.close') {
                browserCloseCount += 1;
              } else if (msg['id'] != null) {
                ws.add(
                  jsonEncode(<String, Object?>{
                    'id': msg['id'],
                    'result': const <String, Object?>{},
                  }),
                );
              }
            });
            return;
          }
          req.response.statusCode = 404;
          await req.response.close();
        });

        await File(
          p.join(tmp.path, 'DevToolsActivePort'),
        ).writeAsString('${server.port}\n/devtools/browser/orphan\n');

        final engine = ManagedCdpBrowserEngine(userDataDir: tmp.path);
        addTearDown(() async => engine.dispose());

        final endpoint = await engine.ensureRunning();
        expect(browserCloseCount, greaterThanOrEqualTo(1));
        expect(endpoint, 'http://127.0.0.1:${server.port}');
      },
    );
  });
}
