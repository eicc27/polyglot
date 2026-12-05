import 'package:flutter/foundation.dart';

import '../infra/json_store.dart';

/// User theme preference persisted in settings.
enum ThemePreference {
  system('system'),
  light('light'),
  dark('dark');

  const ThemePreference(this.wireValue);
  final String wireValue;

  static ThemePreference fromWire(String? value) => switch (value) {
    'light' => ThemePreference.light,
    'dark' => ThemePreference.dark,
    _ => ThemePreference.system,
  };
}

/// Immutable user settings persisted locally as JSON.
final class AppSettings {
  const AppSettings({
    this.agentExecutablePaths = const {},
    this.defaultWorkspace,
    this.accentColorId = defaultAccentColorId,
    this.themePreference = ThemePreference.system,
    this.recentWorkspaces = const [],
    this.hasCompletedFirstRun = false,
  });

  static const String defaultAccentColorId = 'supernova';

  factory AppSettings.fromJson(Map<String, Object?> json) {
    final execPaths = <String, String>{};
    final rawExec = json['agentExecutablePaths'];
    if (rawExec is Map<Object?, Object?>) {
      for (final MapEntry(:key, :value) in rawExec.entries) {
        if (key is String && value is String && value.trim().isNotEmpty) {
          execPaths[key] = value.trim();
        }
      }
    }

    final rawRecents = json['recentWorkspaces'];
    final recents = rawRecents is List<Object?>
        ? rawRecents
              .whereType<String>()
              .map((item) => item.trim())
              .where((item) => item.isNotEmpty)
              .toList(growable: false)
        : const <String>[];

    final defaultWs = json['defaultWorkspace'];
    final accent = json['accentColorId'];
    final theme = json['themePreference'];
    final firstRun = json['hasCompletedFirstRun'];

    return AppSettings(
      agentExecutablePaths: Map<String, String>.unmodifiable(execPaths),
      defaultWorkspace: defaultWs is String && defaultWs.trim().isNotEmpty
          ? defaultWs.trim()
          : null,
      accentColorId: accent is String && accent.trim().isNotEmpty
          ? accent.trim()
          : defaultAccentColorId,
      themePreference: ThemePreference.fromWire(theme is String ? theme : null),
      recentWorkspaces: List<String>.unmodifiable(recents),
      hasCompletedFirstRun: firstRun is bool ? firstRun : false,
    );
  }

  /// Optional per-agent executable path overrides keyed by agent profile ID.
  final Map<String, String> agentExecutablePaths;

  /// Optional default workspace directory opened for new sessions.
  final String? defaultWorkspace;

  /// Selected UI accent color identifier (resolved by the UI theme layer).
  final String accentColorId;

  /// Light / dark / system theme setting.
  final ThemePreference themePreference;

  /// Most-recently-used workspace paths (most recent first).
  final List<String> recentWorkspaces;

  /// Whether the first-run Agents card has been dismissed/completed.
  final bool hasCompletedFirstRun;

  /// Returns the configured executable path override for [agentId], if any.
  String? executableOverrideFor(String agentId) =>
      agentExecutablePaths[agentId];

  AppSettings copyWith({
    Map<String, String>? agentExecutablePaths,
    String? defaultWorkspace,
    bool clearDefaultWorkspace = false,
    String? accentColorId,
    ThemePreference? themePreference,
    List<String>? recentWorkspaces,
    bool? hasCompletedFirstRun,
  }) => AppSettings(
    agentExecutablePaths: agentExecutablePaths ?? this.agentExecutablePaths,
    defaultWorkspace: clearDefaultWorkspace
        ? null
        : (defaultWorkspace ?? this.defaultWorkspace),
    accentColorId: accentColorId ?? this.accentColorId,
    themePreference: themePreference ?? this.themePreference,
    recentWorkspaces: recentWorkspaces ?? this.recentWorkspaces,
    hasCompletedFirstRun: hasCompletedFirstRun ?? this.hasCompletedFirstRun,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'agentExecutablePaths': agentExecutablePaths,
    'defaultWorkspace': ?defaultWorkspace,
    'accentColorId': accentColorId,
    'themePreference': themePreference.wireValue,
    'recentWorkspaces': recentWorkspaces,
    'hasCompletedFirstRun': hasCompletedFirstRun,
  };
}

/// Loads, holds, and persists [AppSettings] via [JsonStore].
final class SettingsService extends ChangeNotifier {
  SettingsService({
    required this._store,
    AppSettings initial = const AppSettings(),
  }) : _settings = initial;

  final JsonStore _store;
  AppSettings _settings;
  bool _loaded = false;

  AppSettings get settings => _settings;
  bool get isLoaded => _loaded;

  /// Loads settings from disk, falling back to defaults if absent or unreadable.
  Future<void> load() async {
    try {
      final raw = await _store.read();
      if (raw != null) {
        _settings = AppSettings.fromJson(raw);
      }
    } catch (_) {
      // Keep default settings if the stored file is malformed.
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  /// Applies [mutate], notifies listeners immediately, and persists to disk.
  Future<void> update(AppSettings Function(AppSettings current) mutate) async {
    final next = mutate(_settings);
    _settings = next;
    notifyListeners();
    await _store.write(next.toJson());
  }

  /// Sets or clears the executable override for [agentId].
  Future<void> setAgentExecutablePath(String agentId, String? path) {
    final trimmed = path?.trim();
    return update((current) {
      final map = Map<String, String>.of(current.agentExecutablePaths);
      if (trimmed == null || trimmed.isEmpty) {
        map.remove(agentId);
      } else {
        map[agentId] = trimmed;
      }
      return current.copyWith(
        agentExecutablePaths: Map<String, String>.unmodifiable(map),
      );
    });
  }

  /// Sets or clears the default workspace path.
  Future<void> setDefaultWorkspace(String? path) {
    final trimmed = path?.trim();
    return update(
      (current) => trimmed == null || trimmed.isEmpty
          ? current.copyWith(clearDefaultWorkspace: true)
          : current.copyWith(defaultWorkspace: trimmed),
    );
  }

  /// Updates the user-selectable accent color identifier.
  Future<void> setAccentColorId(String accentColorId) =>
      update((current) => current.copyWith(accentColorId: accentColorId));

  /// Updates the light/dark/system theme preference.
  Future<void> setThemePreference(ThemePreference preference) =>
      update((current) => current.copyWith(themePreference: preference));

  /// Marks the first-run Agents onboarding card as completed.
  Future<void> markFirstRunCompleted() =>
      update((current) => current.copyWith(hasCompletedFirstRun: true));
}
