import 'dart:io';

import 'package:path/path.dart' as p;

import '../infra/app_paths.dart';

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
    return AgentProfile(
      id: id,
      name: name,
      command: command,
      args: args,
      env: Map<String, String>.unmodifiable(env),
      loginCommandHint: json['loginCommandHint'] is String
          ? json['loginCommandHint']! as String
          : null,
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
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'command': command,
    'args': args,
    'env': env,
    'loginCommandHint': ?loginCommandHint,
  };
}

/// Built-in agent profile presets.
abstract final class AgentPresets {
  /// Default M1 preset for Google Antigravity (`agy acp`).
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
    );
  }

  /// Default presets bundled in M1 (more agents unlock in M3).
  static List<AgentProfile> defaults({Map<String, String>? environment}) =>
      List<AgentProfile>.unmodifiable([agy(environment: environment)]);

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
}
