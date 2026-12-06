import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'app_settings.dart';

/// Display metadata for a workspace directory.
final class WorkspaceEntry {
  const WorkspaceEntry({required this.path, required this.displayName});

  factory WorkspaceEntry.fromPath(String rawPath) {
    final normalized = p.normalize(rawPath);
    final base = p.basename(normalized);
    return WorkspaceEntry(
      path: normalized,
      displayName: base.isNotEmpty ? base : normalized,
    );
  }

  final String path;
  final String displayName;
}

/// Manages the active workspace selection and recent workspace history.
final class WorkspaceService extends ChangeNotifier {
  WorkspaceService({required this._settingsService, this.maxRecentCount = 10})
    : _activeWorkspacePath = _settingsService.settings.defaultWorkspace {
    _settingsService.addListener(_syncFromSettings);
  }

  final SettingsService _settingsService;
  final int maxRecentCount;
  String? _activeWorkspacePath;
  bool _explicitlyCleared = false;

  /// Currently selected workspace directory path, or `null` for folderless chat.
  String? get activeWorkspacePath => _explicitlyCleared
      ? null
      : (_activeWorkspacePath ?? _settingsService.settings.defaultWorkspace);

  /// Clears the active workspace selection so the next session runs without a folder.
  void clearActiveWorkspace() {
    if (_activeWorkspacePath == null && _explicitlyCleared) return;
    _activeWorkspacePath = null;
    _explicitlyCleared = true;
    notifyListeners();
  }

  /// Most recently used workspaces, capped to [limit] (default 3 for M1 empty state).
  List<WorkspaceEntry> recentWorkspaces({int limit = 3}) {
    final recents = _settingsService.settings.recentWorkspaces;
    final capped = recents.take(limit).map(WorkspaceEntry.fromPath);
    return List<WorkspaceEntry>.unmodifiable(capped);
  }

  /// Checks whether [path] refers to an existing directory on disk.
  Future<bool> exists(String path) => Directory(p.normalize(path)).exists();

  /// Selects [path] as the active workspace and promotes it in recent history.
  Future<void> selectWorkspace(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      clearActiveWorkspace();
      return;
    }
    final normalized = p.normalize(trimmed);

    _activeWorkspacePath = normalized;
    _explicitlyCleared = false;
    notifyListeners();

    await _settingsService.update((current) {
      final updated = <String>[
        normalized,
        ...current.recentWorkspaces.where(
          (existing) => !_samePath(existing, normalized),
        ),
      ].take(maxRecentCount).toList(growable: false);
      return current.copyWith(
        recentWorkspaces: List<String>.unmodifiable(updated),
      );
    });
  }

  /// Removes [path] from recent workspaces (e.g., if a folder was deleted).
  Future<void> removeRecentWorkspace(String path) {
    final normalized = p.normalize(path.trim());
    return _settingsService.update((current) {
      final remaining = current.recentWorkspaces
          .where((existing) => !_samePath(existing, normalized))
          .toList(growable: false);
      return current.copyWith(
        recentWorkspaces: List<String>.unmodifiable(remaining),
      );
    });
  }

  void _syncFromSettings() {
    _activeWorkspacePath ??= _settingsService.settings.defaultWorkspace;
    notifyListeners();
  }

  static bool _samePath(String a, String b) {
    final normA = p.normalize(a);
    final normB = p.normalize(b);
    return Platform.isWindows
        ? normA.toLowerCase() == normB.toLowerCase()
        : normA == normB;
  }

  @override
  void dispose() {
    _settingsService.removeListener(_syncFromSettings);
    super.dispose();
  }
}
