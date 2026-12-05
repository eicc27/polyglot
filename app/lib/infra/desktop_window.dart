import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

/// Safe facade over `window_manager` for integrated desktop window chrome.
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
}
