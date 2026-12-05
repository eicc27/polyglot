import 'dart:io';

import 'package:path/path.dart' as p;

/// Single file or directory match returned by [WorkspaceFileIndexer] for `@` mentions.
final class WorkspaceContextItem {
  const WorkspaceContextItem({
    required this.absolutePath,
    required this.relativePath,
    required this.name,
    required this.parentDir,
    required this.isDirectory,
    this.byteSize,
  });

  final String absolutePath;
  final String relativePath;
  final String name;
  final String parentDir;
  final bool isDirectory;
  final int? byteSize;

  String get metaLabel {
    if (isDirectory) return 'Folder';
    final sz = byteSize;
    if (sz == null || sz <= 0) return '';
    if (sz < 1024) return '$sz B';
    if (sz < 1024 * 1024) return '${(sz / 1024).toStringAsFixed(1)} KB';
    return '${(sz / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Fast, ignore-aware workspace file & folder scanner powering the `@` context picker.
abstract final class WorkspaceFileIndexer {
  static const Set<String> _ignoredDirs = <String>{
    '.git',
    '.dart_tool',
    '.idea',
    '.vscode',
    'node_modules',
    'build',
    'dist',
    'out',
    '.next',
    'target',
    '__pycache__',
    '.venv',
    'venv',
    '.gradle',
    'Pods',
  };

  /// Scans [workspacePath] up to [maxEntries] items and filters/ranks by [query].
  static Future<List<WorkspaceContextItem>> search({
    required String workspacePath,
    required String query,
    int limit = 12,
    int maxScanEntries = 600,
  }) async {
    final root = Directory(workspacePath);
    if (!await root.exists()) return const [];

    final normRoot = p.normalize(workspacePath);
    final ignorePatterns = await _readSimpleGitignore(normRoot);
    final items = <WorkspaceContextItem>[];
    final queue = <Directory>[root];

    while (queue.isNotEmpty && items.length < maxScanEntries) {
      final dir = queue.removeAt(0);
      List<FileSystemEntity> children;
      try {
        children = await dir.list(followLinks: false).toList();
      } catch (_) {
        continue;
      }

      for (final entity in children) {
        if (items.length >= maxScanEntries) break;
        final base = p.basename(entity.path);
        if (base.isEmpty) continue;

        final isDir = entity is Directory;
        if (isDir && _ignoredDirs.contains(base)) continue;
        if (base.startsWith('.') && base != '.env' && base != '.gitignore') {
          continue;
        }

        final rel = p
            .relative(entity.path, from: normRoot)
            .replaceAll('\\', '/');
        if (_matchesIgnore(rel, base, ignorePatterns)) continue;

        final parent = p.posix.dirname(rel);
        int? size;
        if (!isDir && entity is File) {
          try {
            size = await entity.length();
          } catch (_) {}
        }

        items.add(
          WorkspaceContextItem(
            absolutePath: entity.path,
            relativePath: isDir ? '$rel/' : rel,
            name: isDir ? '$base/' : base,
            parentDir: parent == '.' ? '' : '$parent/',
            isDirectory: isDir,
            byteSize: size,
          ),
        );

        if (isDir) {
          queue.add(entity);
        }
      }
    }

    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      items.sort((a, b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
        return a.relativePath.compareTo(b.relativePath);
      });
      return items.take(limit).toList(growable: false);
    }

    final scored = <(int score, WorkspaceContextItem item)>[];
    for (final item in items) {
      final score = _score(item, q);
      if (score > 0) scored.add((score, item));
    }
    scored.sort((a, b) {
      final cmp = b.$1.compareTo(a.$1);
      if (cmp != 0) return cmp;
      return a.$2.relativePath.length.compareTo(b.$2.relativePath.length);
    });
    return scored.take(limit).map((e) => e.$2).toList(growable: false);
  }

  static int _score(WorkspaceContextItem item, String q) {
    final name = item.name.toLowerCase();
    final rel = item.relativePath.toLowerCase();
    if (name == q || name == '$q/') return 1000;
    if (name.startsWith(q)) return 600;
    if (name.contains(q)) return 400;
    if (rel.contains(q)) return 250;
    // Simple subsequence fuzzy match
    var qi = 0;
    for (var i = 0; i < rel.length && qi < q.length; i++) {
      if (rel[i] == q[qi]) qi++;
    }
    if (qi == q.length) return 100;
    return 0;
  }

  static Future<List<String>> _readSimpleGitignore(String rootPath) async {
    final f = File(p.join(rootPath, '.gitignore'));
    if (!await f.exists()) return const [];
    try {
      final lines = await f.readAsLines();
      return lines
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('#') && !l.startsWith('!'))
          .map((l) => l.replaceAll('\\', '/').replaceAll(RegExp(r'^/|/$'), ''))
          .where((l) => l.isNotEmpty && !l.contains('*'))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static bool _matchesIgnore(String rel, String base, List<String> patterns) {
    for (final pat in patterns) {
      if (base == pat || rel == pat || rel.startsWith('$pat/')) return true;
    }
    return false;
  }
}
