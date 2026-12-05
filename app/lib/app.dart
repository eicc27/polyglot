import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'agents/agent_detector.dart';
import 'agents/agent_profile.dart';
import 'infra/app_paths.dart';
import 'infra/json_store.dart';
import 'infra/log_buffer.dart';
import 'infra/process_runner.dart';
import 'services/app_settings.dart';
import 'services/command_registry.dart';
import 'services/workspace_service.dart';
import 'session/agent_state_event.dart';
import 'session/session_controller.dart';
import 'ui/design/polyglot_theme.dart';
import 'ui/shell/app_shell.dart';

/// Composition root creating all backend layers once and wiring the UI shell.
final class PolyglotApp extends StatefulWidget {
  const PolyglotApp({super.key, this.settingsService});

  /// Optional pre-loaded [SettingsService] for instant first-frame theming.
  final SettingsService? settingsService;

  @override
  State<PolyglotApp> createState() => _PolyglotAppState();
}

final class _PolyglotAppState extends State<PolyglotApp> {
  late final AppPaths _paths;
  late final SettingsService _settingsService;
  late final bool _ownsSettingsService;
  late final WorkspaceService _workspaceService;
  late final LogBuffer _logBuffer;
  late final ProcessRunner _processRunner;
  late final AgentDetector _agentDetector;
  late final AgentStateEventBus _eventBus;
  late final SessionManager _sessionManager;
  late final CommandRegistry _commandRegistry;
  late final AgentProfile _defaultProfile;

  @override
  void initState() {
    super.initState();
    _paths = AppPaths.resolve();
    if (widget.settingsService != null) {
      _settingsService = widget.settingsService!;
      _ownsSettingsService = false;
    } else {
      _settingsService = SettingsService(
        store: JsonStore(filePath: _paths.settingsFilePath),
      );
      _ownsSettingsService = true;
      unawaited(_settingsService.load());
    }
    _workspaceService = WorkspaceService(settingsService: _settingsService);
    _logBuffer = LogBuffer();
    _processRunner = const IoProcessRunner();
    _agentDetector = AgentDetector(processRunner: _processRunner);
    _eventBus = AgentStateEventBus();
    _sessionManager = SessionManager(
      processRunner: _processRunner,
      eventBus: _eventBus,
      logBuffer: _logBuffer,
    );
    _commandRegistry = CommandRegistry();
    _defaultProfile = AgentPresets.agy();
  }

  @override
  void dispose() {
    unawaited(_sessionManager.closeAll());
    _sessionManager.dispose();
    unawaited(_eventBus.dispose());
    _workspaceService.dispose();
    _logBuffer.dispose();
    _commandRegistry.dispose();
    if (_ownsSettingsService) {
      _settingsService.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _settingsService,
    builder: (context, _) {
      final settings = _settingsService.settings;
      final themeMode = switch (settings.themePreference) {
        ThemePreference.system => ThemeMode.system,
        ThemePreference.light => ThemeMode.light,
        ThemePreference.dark => ThemeMode.dark,
      };
      return MaterialApp(
        title: 'Polyglot',
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: Duration.zero,
        themeMode: themeMode,
        theme: buildPolyglotTheme(
          brightness: Brightness.light,
          accentId: settings.accentColorId,
        ),
        darkTheme: buildPolyglotTheme(
          brightness: Brightness.dark,
          accentId: settings.accentColorId,
        ),
        home: AppShell(
          settingsService: _settingsService,
          workspaceService: _workspaceService,
          sessionManager: _sessionManager,
          commandRegistry: _commandRegistry,
          agentDetector: _agentDetector,
          logBuffer: _logBuffer,
          defaultProfile: _defaultProfile,
        ),
      );
    },
  );
}
