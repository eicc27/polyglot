import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Category of an item attached to a composer prompt turn.
enum ComposerAttachmentKind { file, folder, image }

/// Immutable attachment shown in the uniform 28px single-line composer strip
/// and serialized into ACP prompt content blocks on submit.
final class ComposerAttachment {
  const ComposerAttachment({
    required this.id,
    required this.kind,
    required this.displayName,
    this.path,
    this.relativePath,
    this.mimeType,
    this.bytes,
    this.byteSize,
  });

  factory ComposerAttachment.file({
    required String id,
    required String absolutePath,
    String? relativePath,
    int? byteSize,
  }) => ComposerAttachment(
    id: id,
    kind: ComposerAttachmentKind.file,
    displayName: p.basename(absolutePath),
    path: absolutePath,
    relativePath: relativePath,
    byteSize: byteSize,
  );

  factory ComposerAttachment.folder({
    required String id,
    required String absolutePath,
    String? relativePath,
  }) {
    final name = p.basename(absolutePath);
    return ComposerAttachment(
      id: id,
      kind: ComposerAttachmentKind.folder,
      displayName: name.endsWith('/') ? name : '$name/',
      path: absolutePath,
      relativePath: relativePath,
    );
  }

  factory ComposerAttachment.image({
    required String id,
    required String displayName,
    required String mimeType,
    required Uint8List bytes,
    String? path,
  }) => ComposerAttachment(
    id: id,
    kind: ComposerAttachmentKind.image,
    displayName: displayName,
    path: path,
    mimeType: mimeType,
    bytes: bytes,
    byteSize: bytes.length,
  );

  final String id;
  final ComposerAttachmentKind kind;
  final String displayName;
  final String? path;
  final String? relativePath;
  final String? mimeType;
  final Uint8List? bytes;
  final int? byteSize;

  /// Concise human-readable file size badge (`214 KB`, `1.2 MB`).
  String? get formattedSize {
    final sz = byteSize ?? bytes?.length;
    if (sz == null || sz <= 0) return null;
    if (sz < 1024) return '$sz B';
    if (sz < 1024 * 1024) return '${(sz / 1024).round()} KB';
    return '${(sz / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
