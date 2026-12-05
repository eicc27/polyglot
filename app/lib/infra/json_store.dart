import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Atomic JSON object reader/writer for local settings and state files.
final class JsonStore {
  const JsonStore({required this.filePath});

  final String filePath;

  /// Reads the JSON object from [filePath], or returns `null` if absent.
  Future<Map<String, Object?>?> read() async {
    final file = File(filePath);
    if (!await file.exists()) return null;

    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return null;

    final decoded = jsonDecode(raw);
    if (decoded is! Map<Object?, Object?>) {
      throw FormatException(
        'Expected JSON object in $filePath, got ${decoded.runtimeType}.',
      );
    }
    return <String, Object?>{
      for (final MapEntry(:key, :value) in decoded.entries)
        if (key is String) key: value,
    };
  }

  /// Writes [data] atomically using a sibling temp file and rename.
  Future<void> write(Map<String, Object?> data) async {
    final file = File(filePath);
    await file.parent.create(recursive: true);

    final encoded = const JsonEncoder.withIndent('  ').convert(data);
    final tempPath = p.join(file.parent.path, '${p.basename(filePath)}.tmp');
    final tempFile = File(tempPath);
    await tempFile.writeAsString('$encoded\n', flush: true);

    // On Windows, rename fails if the target exists; overwrite cleanly.
    if (Platform.isWindows && await file.exists()) {
      await file.delete();
    }
    await tempFile.rename(filePath);
  }
}
