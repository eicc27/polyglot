import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:polyglot/agents/agent_profile.dart';
import 'package:polyglot/infra/json_store.dart';
import 'package:polyglot/infra/polyglot_db.dart';
import 'package:polyglot/infra/process_runner.dart';
import 'package:polyglot/l10n/l10n.dart';
import 'package:polyglot/services/app_settings.dart';
import 'package:polyglot/services/workspace_service.dart';
import 'package:polyglot/session/agent_state_event.dart';
import 'package:polyglot/session/session_controller.dart';
import 'package:polyglot/ui/design/glow_layer.dart';
import 'package:polyglot/ui/design/polyglot_theme.dart';
import 'package:polyglot/ui/shell/sidebar_panel.dart';

final class _StubProcessRunner implements ProcessRunner {
  const _StubProcessRunner();

  @override
  Future<String?> findExecutable(
    String command, {
    List<String> extraSearchPaths = const <String>[],
  }) async => null;

  @override
  Future<CommandOutput> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    Duration? timeout,
  }) async => const CommandOutput(exitCode: 0, stdout: '', stderr: '');

  @override
  Future<ManagedProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'SidebarPanel groups sessions under persistent Projects folders and toggles collapse',
    (tester) async {
      final tempRoot = await Directory.systemTemp.createTemp(
        'polyglot_sidebar_proj_',
      );
      final projDir = p.join(tempRoot.path, 'alpha');
      await Directory(projDir).create(recursive: true);

      final settingsService = SettingsService(
        store: JsonStore(filePath: p.join(tempRoot.path, 'settings.json')),
      );
      await settingsService.load();
      final workspaceService = WorkspaceService(
        settingsService: settingsService,
      );
      final db = PolyglotDatabase.inMemory();
      final eventBus = AgentStateEventBus();
      final manager = SessionManager(
        processRunner: const _StubProcessRunner(),
        eventBus: eventBus,
        database: db,
      );

      addTearDown(() async {
        await manager.closeAll();
        manager.dispose();
        await eventBus.dispose();
        db.close();
        workspaceService.dispose();
        settingsService.dispose();
        if (tempRoot.existsSync()) {
          await tempRoot.delete(recursive: true);
        }
      });

      await workspaceService.addProjectFolder(
        projDir,
        name: 'Alpha Project',
      );
      manager.createSession(
        profile: AgentPresets.agy(),
        workspacePath: projDir,
        initialTitle: 'Alpha Investigation',
      );
      manager.createSession(
        profile: AgentPresets.agy(),
        workspacePath: '',
        initialTitle: 'General Chat',
      );

      var addTapped = false;
      final theme = buildPolyglotTheme(
        brightness: Brightness.dark,
        accentId: 'supernova',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PolyglotWindowScope(
              isWindowFocused: true,
              glowEnabled: false,
              fileIconThemeId: 'catppuccin',
              accentId: 'supernova',
              child: SidebarPanel(
                isOpen: true,
                sessionManager: manager,
                workspaceService: workspaceService,
                onAddProjectFolder: () => addTapped = true,
                onNewSession: () {},
                onSelectSession: (_) {},
                onCloseSession: (_) {},
                onOpenSettings: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Projects section, folder name, grouped session, and general session visible.
      expect(find.text('PROJECTS'), findsOneWidget);
      expect(find.text('Alpha Project'), findsOneWidget);
      expect(find.text('Alpha Investigation'), findsOneWidget);
      expect(find.text('General Chat'), findsOneWidget);

      // Tapping project folder collapses its child sessions.
      await tester.tap(find.text('Alpha Project'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha Investigation'), findsNothing);
      expect(find.text('General Chat'), findsOneWidget);

      // Tapping again expands it.
      await tester.tap(find.text('Alpha Project'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha Investigation'), findsOneWidget);

      // Tapping the + icon button triggers onAddProjectFolder.
      await tester.tap(find.byTooltip('Add or create project folder'));
      await tester.pump();
      expect(addTapped, isTrue);
    },
  );
}
