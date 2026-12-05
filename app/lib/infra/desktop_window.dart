import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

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
