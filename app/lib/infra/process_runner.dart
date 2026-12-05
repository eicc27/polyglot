import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Output captured from a short-lived command invocation.
final class CommandOutput {
  const CommandOutput({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;

  bool get succeeded => exitCode == 0;
}

/// Handle to a running child process.
abstract interface class ManagedProcess {
  int get pid;
  Stream<List<int>> get stdout;
  Stream<List<int>> get stderr;
  StreamSink<List<int>> get stdin;
  Future<int> get exitCode;

  /// Requests process termination.
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]);
}

/// Abstraction over OS process execution and executable lookup.
abstract interface class ProcessRunner {
  /// Starts a long-lived child process.
  Future<ManagedProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  });

  /// Runs a short-lived command and captures stdout/stderr.
  Future<CommandOutput> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    Duration? timeout,
  });

  /// Resolves [command] to an existing executable path, or `null` if not found.
  Future<String?> findExecutable(
    String command, {
    List<String> extraSearchPaths = const [],
  });
}

/// Default `dart:io`-backed [ProcessRunner].
final class IoProcessRunner implements ProcessRunner {
  const IoProcessRunner();

  @override
  Future<ManagedProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    final lower = executable.toLowerCase();
    final needsShell =
        Platform.isWindows &&
        (lower.endsWith('.cmd') || lower.endsWith('.bat'));
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      runInShell: needsShell,
    );
    return _IoManagedProcess(process, startedViaShell: needsShell);
  }

  @override
  Future<CommandOutput> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    Duration? timeout,
  }) async {
    final lower = executable.toLowerCase();
    final needsShell =
        Platform.isWindows &&
        (lower.endsWith('.cmd') || lower.endsWith('.bat'));
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      runInShell: needsShell,
    );

    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();

    Future<int> exitFuture = process.exitCode;
    if (timeout != null) {
      exitFuture = exitFuture.timeout(
        timeout,
        onTimeout: () {
          process.kill();
          throw TimeoutException(
            'Command "$executable" timed out after ${timeout.inSeconds}s.',
            timeout,
          );
        },
      );
    }

    final code = await exitFuture;
    final out = await stdoutFuture;
    final err = await stderrFuture;
    return CommandOutput(exitCode: code, stdout: out, stderr: err);
  }

  @override
  Future<String?> findExecutable(
    String command, {
    List<String> extraSearchPaths = const [],
  }) async {
    final trimmed = command.trim();
    if (trimmed.isEmpty) return null;

    // 1. Direct path if absolute or contains path separators.
    if (p.isAbsolute(trimmed) || p.split(trimmed).length > 1) {
      return _resolveCandidateFile(trimmed);
    }

    // 2. Search current process PATH.
    final pathEnv = Platform.environment['PATH'] ?? '';
    final pathSeparator = Platform.isWindows ? ';' : ':';
    final pathDirs = pathEnv
        .split(pathSeparator)
        .map((dir) => dir.trim())
        .where((dir) => dir.isNotEmpty);

    for (final dir in pathDirs) {
      final hit = await _resolveCandidateFile(p.join(dir, trimmed));
      if (hit != null) return hit;
    }

    // 3. Search fallback paths (important for macOS GUI apps missing shell PATH).
    for (final candidate in extraSearchPaths) {
      final resolved = await _resolveCandidateFile(candidate);
      if (resolved != null) return resolved;
      // If an extra path is a directory, check `<dir>/<command>` inside it.
      if (await Directory(candidate).exists()) {
        final nested = await _resolveCandidateFile(p.join(candidate, trimmed));
        if (nested != null) return nested;
      }
    }

    return null;
  }

  Future<String?> _resolveCandidateFile(String candidate) async {
    final normalized = p.normalize(candidate);
    if (Platform.isWindows && p.extension(normalized).isEmpty) {
      // On Windows, PATHEXT executables (.exe/.cmd/.bat/.com) MUST take
      // priority over extensionless POSIX shell shims (e.g., `nodejs/npx`
      // alongside `nodejs/npx.cmd`), which fail Win32 CreateProcess with
      // "%1 is not a valid Win32 application".
      for (final ext in const ['.exe', '.cmd', '.bat', '.com']) {
        final withExt = '$normalized$ext';
        if (await File(withExt).exists()) {
          return withExt;
        }
      }
      return null;
    }
    if (await File(normalized).exists()) {
      return normalized;
    }
    return null;
  }
}

final class _IoManagedProcess implements ManagedProcess {
  _IoManagedProcess(this._process, {this.startedViaShell = false});

  final Process _process;
  final bool startedViaShell;

  @override
  int get pid => _process.pid;

  @override
  Stream<List<int>> get stdout => _process.stdout;

  @override
  Stream<List<int>> get stderr => _process.stderr;

  @override
  StreamSink<List<int>> get stdin => _process.stdin;

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    if (Platform.isWindows && startedViaShell) {
      // Kill the full process tree so cmd.exe wrappers (.cmd/.bat) don't leave
      // child node/agent processes orphaned in the background.
      unawaited(
        Process.run('taskkill', ['/PID', '${_process.pid}', '/T', '/F'])
            .catchError((_) => ProcessResult(0, 1, '', '')),
      );
    }
    return _process.kill(signal);
  }
}
