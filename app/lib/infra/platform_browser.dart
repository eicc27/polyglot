import 'dart:io';

/// Launches external HTTP/HTTPS URLs in the user's native default browser
/// without relying on fragile shell quoting or third-party scripts.
abstract final class PlatformBrowser {
  /// Opens [rawUrl] in the system default browser.
  ///
  /// Only `http` and `https` URLs are permitted. Returns `true` if the OS
  /// launcher started cleanly.
  static Future<bool> openUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    final target = uri.toString();
    try {
      if (Platform.isWindows) {
        // Native Win32 ShellExecute handler: preserves '&', '?', '=' cleanly
        // without cmd.exe metacharacter escaping or PowerShell policy issues.
        await Process.start(
          'rundll32',
          ['url.dll,FileProtocolHandler', target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start(
          'open',
          [target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      await Process.start(
        'xdg-open',
        [target],
        mode: ProcessStartMode.detached,
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
