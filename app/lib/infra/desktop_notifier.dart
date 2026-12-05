import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Lightweight, fail-open native OS notification helper for Windows & macOS.
///
/// Used in M2 to alert the user when an agent requests approval while Polyglot
/// is unfocused, without adding fragile native plugin dependencies.
abstract final class DesktopNotifier {
  static Future<void> notify({
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    final safeTitle = _sanitize(title);
    final safeBody = _sanitize(body);
    if (safeTitle.isEmpty && safeBody.isEmpty) return;

    try {
      if (Platform.isMacOS) {
        final escapedTitle = safeTitle.replaceAll('"', r'\"');
        final escapedBody = safeBody.replaceAll('"', r'\"');
        await Process.run('osascript', [
          '-e',
          'display notification "$escapedBody" with title "$escapedTitle"',
        ]).timeout(const Duration(seconds: 4));
      } else if (Platform.isWindows) {
        final xmlTitle = _escapeXml(safeTitle);
        final xmlBody = _escapeXml(safeBody);
        final script =
            '[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null; '
            '[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] > \$null; '
            '\$xml = New-Object Windows.Data.Xml.Dom.XmlDocument; '
            "\$xml.LoadXml('<toast><visual><binding template=\"ToastText02\"><text id=\"1\">$xmlTitle</text><text id=\"2\">$xmlBody</text></binding></visual></toast>'); "
            '\$toast = [Windows.UI.Notifications.ToastNotification]::new(\$xml); '
            '[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier("Polyglot").Show(\$toast);';
        unawaited(
          Process.run('powershell', [
            '-NoProfile',
            '-NonInteractive',
            '-WindowStyle',
            'Hidden',
            '-Command',
            script,
          ]).timeout(const Duration(seconds: 5), onTimeout: () {
            return ProcessResult(0, 0, '', '');
          }),
        );
      }
    } catch (error) {
      debugPrint('DesktopNotifier.notify skipped: $error');
    }
  }

  static String _sanitize(String raw) => raw
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .trim()
      .replaceAll("'", '');

  static String _escapeXml(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
