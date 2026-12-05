import 'dart:io';

import 'package:path/path.dart' as p;

import '../infra/app_paths.dart';

/// Canonical provider family used to resolve official icons and adapter hooks.
enum AgentProviderKind {
  antigravity('antigravity'),
  codex('codex'),
  custom('custom');

  const AgentProviderKind(this.wireValue);
  final String wireValue;

  static AgentProviderKind fromWire(String? value) => switch (value) {
    'antigravity' || 'agy' => AgentProviderKind.antigravity,
    'codex' || 'openai' => AgentProviderKind.codex,
    _ => AgentProviderKind.custom,
  };
}

/// Configuration describing how to locate and launch an ACP coding agent.
final class AgentProfile {
  const AgentProfile({
    required this.id,
    required this.name,
    required this.command,
    this.args = const [],
    this.env = const {},
    this.versionArgs = const ['--version'],
    this.authCheckArgs = const [],
    this.loginCommandHint,
    this.fallbackSearchPaths = const [],
    this.isBuiltIn = false,
    this.providerKind = AgentProviderKind.custom,
  });

  factory AgentProfile.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    final command = json['command'];
    if (id is! String || name is! String || command is! String) {
      throw const FormatException(
        'AgentProfile requires string fields "id", "name", and "command".',
      );
    }
    final rawArgs = json['args'];
    final args = rawArgs is List<Object?>
        ? rawArgs.whereType<String>().toList(growable: false)
        : const <String>[];
    final rawEnv = json['env'];
    final env = <String, String>{};
    if (rawEnv is Map<Object?, Object?>) {
      for (final MapEntry(:key, :value) in rawEnv.entries) {
        if (key is String && value is String) {
          env[key] = value;
        }
      }
    }
    final kindRaw = json['providerKind'];
    final kind = kindRaw is String
        ? AgentProviderKind.fromWire(kindRaw)
        : (id == 'agy'
              ? AgentProviderKind.antigravity
              : (id == 'codex'
                    ? AgentProviderKind.codex
                    : AgentProviderKind.custom));
    return AgentProfile(
      id: id,
      name: name,
      command: command,
      args: args,
      env: Map<String, String>.unmodifiable(env),
      loginCommandHint: json['loginCommandHint'] is String
          ? json['loginCommandHint']! as String
          : null,
      isBuiltIn: json['isBuiltIn'] is bool ? json['isBuiltIn']! as bool : false,
      providerKind: kind,
    );
  }

  final String id;
  final String name;
  final String command;
  final List<String> args;
  final Map<String, String> env;
  final List<String> versionArgs;
  final List<String> authCheckArgs;
  final String? loginCommandHint;
  final List<String> fallbackSearchPaths;
  final bool isBuiltIn;
  final AgentProviderKind providerKind;

  /// Human-readable command invocation summary (e.g. `agy acp`).
  String get commandSummary =>
      args.isEmpty ? command : '$command ${args.join(' ')}';

  AgentProfile copyWith({
    String? id,
    String? name,
    String? command,
    List<String>? args,
    Map<String, String>? env,
    List<String>? versionArgs,
    List<String>? authCheckArgs,
    String? loginCommandHint,
    List<String>? fallbackSearchPaths,
    bool? isBuiltIn,
    AgentProviderKind? providerKind,
  }) => AgentProfile(
    id: id ?? this.id,
    name: name ?? this.name,
    command: command ?? this.command,
    args: args ?? this.args,
    env: env ?? this.env,
    versionArgs: versionArgs ?? this.versionArgs,
    authCheckArgs: authCheckArgs ?? this.authCheckArgs,
    loginCommandHint: loginCommandHint ?? this.loginCommandHint,
    fallbackSearchPaths: fallbackSearchPaths ?? this.fallbackSearchPaths,
    isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    providerKind: providerKind ?? this.providerKind,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'command': command,
    'args': args,
    'env': env,
    'loginCommandHint': ?loginCommandHint,
    'isBuiltIn': isBuiltIn,
    'providerKind': providerKind.wireValue,
  };
}

/// Built-in agent profile presets supported in M3 (Antigravity + Codex).
abstract final class AgentPresets {
  /// Built-in preset for Google Antigravity (`agy acp`).
  static AgentProfile agy({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    return AgentProfile(
      id: 'agy',
      name: 'Antigravity',
      command: 'agy',
      args: const ['acp'],
      versionArgs: const ['--version'],
      authCheckArgs: const ['usage'],
      loginCommandHint: 'agy',
      fallbackSearchPaths: _agyFallbackPaths(env),
      isBuiltIn: true,
      providerKind: AgentProviderKind.antigravity,
    );
  }

  /// Built-in preset for OpenAI Codex via official `@agentclientprotocol/codex-acp`.
  static AgentProfile codex({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    return AgentProfile(
      id: 'codex',
      name: 'Codex',
      command: 'npx',
      args: const ['-y', '@agentclientprotocol/codex-acp'],
      versionArgs: const [],
      authCheckArgs: const [],
      loginCommandHint: 'codex login',
      fallbackSearchPaths: _nodeFallbackPaths(env),
      isBuiltIn: true,
      providerKind: AgentProviderKind.codex,
    );
  }

  /// Built-in M3 presets (Antigravity + Codex; Gemini CLI intentionally deferred).
  static List<AgentProfile> defaults({Map<String, String>? environment}) =>
      List<AgentProfile>.unmodifiable([
        agy(environment: environment),
        codex(environment: environment),
      ]);

  static List<String> _agyFallbackPaths(Map<String, String> env) {
    final paths = <String>[];
    final home = AppPaths.userHomeDir(environment: env);
    if (Platform.isWindows) {
      final localAppData = env['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        paths.add(p.join(localAppData, 'agy', 'bin', 'agy.exe'));
      }
      if (home != null) {
        paths.add(p.join(home, 'AppData', 'Local', 'agy', 'bin', 'agy.exe'));
      }
    } else {
      if (home != null) {
        paths.add(p.join(home, '.local', 'bin', 'agy'));
        paths.add(p.join(home, '.agy', 'bin', 'agy'));
      }
      paths.add('/opt/homebrew/bin/agy');
      paths.add('/usr/local/bin/agy');
    }
    return List<String>.unmodifiable(paths);
  }

  static List<String> _nodeFallbackPaths(Map<String, String> env) {
    final paths = <String>[];
    final home = AppPaths.userHomeDir(environment: env);
    if (Platform.isWindows) {
      final programFiles = env['ProgramFiles'];
      if (programFiles != null && programFiles.isNotEmpty) {
        paths.add(p.join(programFiles, 'nodejs', 'npx.cmd'));
      }
      if (home != null) {
        paths.add(p.join(home, 'AppData', 'Roaming', 'npm', 'codex-acp.cmd'));
      }
    } else {
      if (home != null) {
        paths.add(p.join(home, '.nvm', 'current', 'bin', 'npx'));
        paths.add(p.join(home, '.volta', 'bin', 'npx'));
      }
      paths.add('/opt/homebrew/bin/npx');
      paths.add('/usr/local/bin/npx');
    }
    return List<String>.unmodifiable(paths);
  }
}
