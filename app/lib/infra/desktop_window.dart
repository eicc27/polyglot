import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../services/app_settings.dart';

/// Parsed target extracted from a clickable `file://` or workspace path link,
/// including optional `#L10` or `#L10-L24` line-range fragments.
@immutable
final class FileLinkTarget {
  const FileLinkTarget({
    required this.path,
    this.startLine,
    this.endLine,
  });

  final String path;
  final int? startLine;
  final int? endLine;

  String? get lineRangeLabel {
    final s = startLine;
    if (s == null || s <= 0) return null;
    final e = endLine;
    if (e != null && e > s) return 'L$s–$e';
    return 'L$s';
  }

  /// Parses `file:///path/to/file.dart#L10-L24`, `path/file.dart:10`, or plain
  /// workspace-relative paths. Returns `null` for `http(s)://` URLs.
  static FileLinkTarget? parse(String rawUrl, {String? workspacePath}) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('mailto:') ||
        lower.startsWith('#')) {
      return null;
    }

    String rawPath = trimmed;
    String? fragment;
    if (lower.startsWith('file://')) {
      final hashIdx = trimmed.indexOf('#');
      if (hashIdx >= 0) {
        fragment = trimmed.substring(hashIdx + 1);
        rawPath = trimmed.substring(0, hashIdx);
      }
      final parsedUri = Uri.tryParse(rawPath);
      if (parsedUri != null) {
        try {
          rawPath = parsedUri.toFilePath(windows: Platform.isWindows);
        } catch (_) {
          rawPath = Uri.decodeFull(parsedUri.path);
        }
      }
    } else {
      final hashIdx = trimmed.indexOf('#');
      if (hashIdx >= 0) {
        fragment = trimmed.substring(hashIdx + 1);
        rawPath = trimmed.substring(0, hashIdx);
      }
    }

    int? startLine;
    int? endLine;
    if (fragment != null && fragment.isNotEmpty) {
      final m = RegExp(
        r'^L?(\d+)(?:\s*[-–]\s*L?(\d+))?$',
        caseSensitive: false,
      ).firstMatch(fragment.trim());
      if (m != null) {
        startLine = int.tryParse(m.group(1)!);
        endLine = m.group(2) != null ? int.tryParse(m.group(2)!) : startLine;
      }
    }

    // Also support trailing `:line` or `:line:col` suffix (preserving Windows drive `C:\`).
    if (startLine == null) {
      final colonMatch = RegExp(r'^(.+?):(\d+)(?::(\d+))?$').firstMatch(rawPath);
      if (colonMatch != null) {
        final candidatePath = colonMatch.group(1)!;
        if (candidatePath.length > 2) {
          rawPath = candidatePath;
          startLine = int.tryParse(colonMatch.group(2)!);
          endLine = startLine;
        }
      }
    }

    final resolved = DesktopWindow.resolveLocalPath(
      rawPath,
      workspacePath: workspacePath,
    );
    return FileLinkTarget(
      path: resolved,
      startLine: startLine,
      endLine: endLine,
    );
  }
}

/// Safe facade over `window_manager` and desktop shell file utilities.
abstract final class DesktopWindow {
  static bool get isSupported =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  /// Applies initial window geometry and hidden native title bar on desktop.
  static void configureInitialWindow() {
    if (!isSupported) return;
    try {
      final window = WindowManager.instance.getCurrent();
      if (window == null) return;
      window.title = 'Polyglot';
      window.titleBarStyle = TitleBarStyle.hidden;
      window.setSize(const Size(1200, 780).toNative(), false);
      window.minimumSize = const Size(760, 520).toNative();
      window.center();
    } catch (error) {
      debugPrint('DesktopWindow.configureInitialWindow skipped: $error');
    }
  }

  static Window? get current {
    if (!isSupported) return null;
    try {
      return WindowManager.instance.getCurrent();
    } catch (_) {
      return null;
    }
  }

  /// Normalizes ACP file paths (handling Windows `/C:/...` prefixes and
  /// resolving relative paths against [workspacePath]).
  static String resolveLocalPath(String rawPath, {String? workspacePath}) {
    var cleaned = rawPath.trim();
    if (cleaned.startsWith('file://')) {
      cleaned = Uri.tryParse(cleaned)?.toFilePath() ?? cleaned;
    }
    if (Platform.isWindows &&
        RegExp(r'^/[A-Za-z]:[/\\]').hasMatch(cleaned)) {
      cleaned = cleaned.substring(1);
    }
    if (workspacePath != null &&
        workspacePath.isNotEmpty &&
        !p.isAbsolute(cleaned)) {
      cleaned = p.join(workspacePath, cleaned);
    }
    return p.normalize(cleaned);
  }

  /// Reveals [rawPath] in Explorer (Windows), Finder (macOS), or the system
  /// file manager (Linux). Fails silently if unavailable.
  static Future<void> revealInFileManager(
    String rawPath, {
    String? workspacePath,
  }) async {
    if (!isSupported) return;
    final resolved = resolveLocalPath(rawPath, workspacePath: workspacePath);
    try {
      if (Platform.isWindows) {
        final exists =
            File(resolved).existsSync() || Directory(resolved).existsSync();
        if (exists) {
          await Process.start('explorer.exe', ['/select,$resolved']);
        } else {
          final parent = p.dirname(resolved);
          await Process.start('explorer.exe', [parent]);
        }
      } else if (Platform.isMacOS) {
        await Process.start('open', ['-R', resolved]);
      } else {
        await Process.start('xdg-open', [p.dirname(resolved)]);
      }
    } catch (error) {
      debugPrint('DesktopWindow.revealInFileManager failed: $error');
    }
  }

  /// Opens [rawPath] in the user's configured external editor (e.g. VS Code,
  /// Cursor, Zed, custom command template) with optional `{line}` jump, falling
  /// back cleanly to the system default application.
  static Future<void> openInExternalEditor(
    String rawPath, {
    String? workspacePath,
    int? line,
    AppSettings? settings,
  }) async {
    if (!isSupported) return;
    final resolved = resolveLocalPath(rawPath, workspacePath: workspacePath);
    final template = settings?.effectiveExternalEditorCommand.trim() ?? '';
    if (template.isEmpty) {
      await openInDefaultApp(resolved, workspacePath: workspacePath);
      return;
    }

    final targetLine = (line != null && line > 0) ? line : 1;
    final tokens = _tokenizeCommandTemplate(
      template,
      file: resolved,
      line: '$targetLine',
    );
    if (tokens.isEmpty) {
      await openInDefaultApp(resolved, workspacePath: workspacePath);
      return;
    }

    try {
      await Process.start(
        tokens.first,
        tokens.sublist(1),
        mode: ProcessStartMode.detached,
        runInShell: Platform.isWindows,
      );
    } catch (error) {
      debugPrint(
        'DesktopWindow.openInExternalEditor failed ($tokens), falling back: $error',
      );
      await openInDefaultApp(resolved, workspacePath: workspacePath);
    }
  }

  /// Splits a command template like `code --goto "{file}:{line}"` into argv
  /// tokens while substituting `{file}` and `{line}` safely.
  static List<String> _tokenizeCommandTemplate(
    String template, {
    required String file,
    required String line,
  }) {
    final tokens = <String>[];
    final current = StringBuffer();
    String? quote;
    for (var i = 0; i < template.length; i++) {
      final ch = template[i];
      if (quote != null) {
        if (ch == quote) {
          quote = null;
        } else {
          current.write(ch);
        }
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == ' ' || ch == '\t') {
        if (current.isNotEmpty) {
          tokens.add(
            current
                .toString()
                .replaceAll('{file}', file)
                .replaceAll('{line}', line),
          );
          current.clear();
        }
      } else {
        current.write(ch);
      }
    }
    if (current.isNotEmpty) {
      tokens.add(
        current
            .toString()
            .replaceAll('{file}', file)
            .replaceAll('{line}', line),
      );
    }
    return tokens;
  }

  /// Opens [rawPath] in the user's default editor/application.
  static Future<void> openInDefaultApp(
    String rawPath, {
    String? workspacePath,
  }) async {
    if (!isSupported) return;
    final resolved = resolveLocalPath(rawPath, workspacePath: workspacePath);
    try {
      if (Platform.isWindows) {
        await Process.start(
          'cmd',
          ['/c', 'start', '', resolved],
          runInShell: false,
        );
      } else if (Platform.isMacOS) {
        await Process.start('open', [resolved]);
      } else {
        await Process.start('xdg-open', [resolved]);
      }
    } catch (error) {
      debugPrint('DesktopWindow.openInDefaultApp failed: $error');
    }
  }
}
