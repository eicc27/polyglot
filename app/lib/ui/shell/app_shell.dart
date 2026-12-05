import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../agents/agent_detector.dart';
import '../../agents/agent_profile.dart';
import '../../infra/desktop_window.dart';
import '../../infra/log_buffer.dart';
import '../../services/app_settings.dart';
import '../../services/command_registry.dart';
import '../../services/workspace_service.dart';
import '../../session/agent_state_event.dart';
import '../../session/session_controller.dart';
import '../design/polyglot_theme.dart';
import '../features/empty/empty_state_view.dart';
import '../features/palette/command_palette.dart';
import '../features/settings/settings_dialog.dart';
import '../features/transcript/transcript_view.dart';
import 'context_panel.dart';
import 'sidebar_panel.dart';
import 'title_bar.dart';

/// Root desktop shell combining integrated title bar, collapsible sidebar,
/// empty state / document transcript, collapsible Log panel, and ⌘K palette.
final class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.settingsService,
    required this.workspaceService,
    required this.sessionManager,
    required this.commandRegistry,
    required this.agentDetector,
    required this.logBuffer,
    required this.defaultProfile,
  });

  final SettingsService settingsService;
  final WorkspaceService workspaceService;
  final SessionManager sessionManager;
  final CommandRegistry commandRegistry;
  final AgentDetector agentDetector;
  final LogBuffer logBuffer;
  final AgentProfile defaultProfile;

  @override
  State<AppShell> createState() => _AppShellState();
}

final class _AppShellState extends State<AppShell> {
  static const double _dockSinglePanelMinWidth = 920;
  static const double _dockBothPanelsMinWidth = 1080;

  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocusNode = FocusNode();

  ListenerId? _windowListenerId;
  bool _isMaximized = false;
  double _lastShellWidth = 1200;

  bool _sidebarOpen = false;
  bool _contextPanelOpen = false;
  bool _paletteOpen = false;
  bool _isDetecting = false;
  AgentDetectionResult? _detection;

  @override
  void initState() {
    super.initState();
    _registerCommands();
    _isMaximized = DesktopWindow.current?.isMaximized ?? false;
    if (DesktopWindow.isSupported) {
      try {
        _windowListenerId = WindowManager.instance.addListener(_onWindowEvent);
      } catch (_) {
        // Ignore in headless/test environments.
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_detectAgent());
      if (mounted) _composerFocusNode.requestFocus();
    });
  }

  void _onWindowEvent(WindowEvent event) {
    if (event is WindowMaximizedEvent || event is WindowRestoredEvent) {
      final maximized = DesktopWindow.current?.isMaximized ?? false;
      if (maximized != _isMaximized && mounted) {
        setState(() => _isMaximized = maximized);
      }
    }
  }

  @override
  void dispose() {
    if (_windowListenerId != null) {
      try {
        WindowManager.instance.removeListener(_windowListenerId!);
      } catch (_) {
        // Ignore cleanup errors on exit.
      }
    }
    _composerController.dispose();
    _composerFocusNode.dispose();
    super.dispose();
  }

  void _registerCommands() {
    widget.commandRegistry.registerAll([
      AppCommand(
        id: 'session.new',
        title: 'New session',
        category: 'Session',
        shortcut: DefaultShortcuts.newSession,
        execute: _startNewSessionView,
      ),
      AppCommand(
        id: 'view.toggle_sidebar',
        title: 'Toggle sidebar',
        category: 'View',
        shortcut: DefaultShortcuts.toggleSidebar,
        execute: _toggleSidebar,
      ),
      AppCommand(
        id: 'view.toggle_context_panel',
        title: 'Toggle context panel (Log)',
        category: 'View',
        shortcut: DefaultShortcuts.toggleContextPanel,
        execute: _toggleContextPanel,
      ),
      AppCommand(
        id: 'composer.focus',
        title: 'Focus composer',
        category: 'Session',
        shortcut: DefaultShortcuts.focusComposer,
        execute: _focusComposer,
      ),
      AppCommand(
        id: 'agent.stop',
        title: 'Stop active turn',
        category: 'Agent',
        shortcut: DefaultShortcuts.stopAgent,
        isEnabled: () =>
            widget.sessionManager.activeSession?.state.isBusy ?? false,
        execute: _stopActiveTurn,
      ),
      AppCommand(
        id: 'workspace.open',
        title: 'Open workspace folder…',
        category: 'Workspace',
        execute: _pickWorkspaceFolder,
      ),
      AppCommand(
        id: 'agent.recheck',
        title: 'Re-detect local agents',
        category: 'Agent',
        execute: _detectAgent,
      ),
      AppCommand(
        id: 'app.settings',
        title: 'Open Settings…',
        category: 'App',
        shortcut: const ShortcutDescriptor(
          keyId: ',',
          macLabel: '⌘,',
          windowsLabel: 'Ctrl+,',
        ),
        execute: _openSettings,
      ),
      AppCommand(
        id: 'theme.system',
        title: 'Theme: Follow system',
        category: 'Appearance',
        execute: () =>
            widget.settingsService.setThemePreference(ThemePreference.system),
      ),
      AppCommand(
        id: 'theme.dark',
        title: 'Theme: Dark ("Deep Field")',
        category: 'Appearance',
        execute: () =>
            widget.settingsService.setThemePreference(ThemePreference.dark),
      ),
      AppCommand(
        id: 'theme.light',
        title: 'Theme: Light ("Flight Manual")',
        category: 'Appearance',
        execute: () =>
            widget.settingsService.setThemePreference(ThemePreference.light),
      ),
    ]);
  }

  Future<void> _detectAgent() async {
    if (!mounted) return;
    setState(() => _isDetecting = true);
    final override = widget.settingsService.settings.executableOverrideFor(
      widget.defaultProfile.id,
    );

    // Phase 1: fast local binary + version check (no network latency)
    final fastResult = await widget.agentDetector.detect(
      widget.defaultProfile,
      executableOverride: override,
      checkAuth: false,
    );
    if (!mounted) return;
    setState(() => _detection = fastResult);

    if (!fastResult.installed) {
      setState(() => _isDetecting = false);
      return;
    }

    // Phase 2: async sign-in verification
    final fullResult = await widget.agentDetector.detect(
      widget.defaultProfile,
      executableOverride: override,
      checkAuth: true,
    );
    if (!mounted) return;
    setState(() {
      _detection = fullResult;
      _isDetecting = false;
    });
  }

  void _toggleSidebar() {
    setState(() {
      _sidebarOpen = !_sidebarOpen;
      if (_sidebarOpen && _lastShellWidth < _dockBothPanelsMinWidth) {
        _contextPanelOpen = false;
      }
    });
  }

  void _toggleContextPanel() {
    setState(() {
      _contextPanelOpen = !_contextPanelOpen;
      if (_contextPanelOpen && _lastShellWidth < _dockBothPanelsMinWidth) {
        _sidebarOpen = false;
      }
    });
  }

  void _togglePalette() {
    if (_paletteOpen) {
      _dismissPalette(restoreComposerFocus: true);
    } else {
      setState(() => _paletteOpen = true);
    }
  }

  void _dismissPalette({required bool restoreComposerFocus}) {
    if (!_paletteOpen) return;
    setState(() => _paletteOpen = false);
    if (restoreComposerFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_paletteOpen) {
          _composerFocusNode.requestFocus();
        }
      });
    }
  }

  void _openLogPanel() {
    if (!_contextPanelOpen) {
      setState(() {
        _contextPanelOpen = true;
        if (_lastShellWidth < _dockBothPanelsMinWidth) {
          _sidebarOpen = false;
        }
      });
    }
  }

  void _focusComposer() {
    if (_paletteOpen) {
      setState(() => _paletteOpen = false);
    }
    _composerFocusNode.requestFocus();
  }

  void _startNewSessionView() {
    widget.sessionManager.selectSession(null);
    _composerFocusNode.requestFocus();
  }

  void _stopActiveTurn() {
    widget.sessionManager.activeSession?.cancelTurn();
  }

  Future<void> _pickWorkspaceFolder() async {
    final chosen = await getDirectoryPath(
      initialDirectory: widget.workspaceService.activeWorkspacePath,
      confirmButtonText: 'Select Workspace',
    );
    if (chosen != null && chosen.trim().isNotEmpty) {
      await _selectWorkspace(chosen);
    }
  }

  Future<void> _selectWorkspace(String path) async {
    await widget.workspaceService.selectWorkspace(path);
  }

  Future<void> _submitFromEmptyState(String text) async {
    var ws = widget.workspaceService.activeWorkspacePath;
    if (ws == null || ws.isEmpty) {
      final chosen = await getDirectoryPath(
        confirmButtonText: 'Select Workspace',
      );
      if (chosen == null || chosen.trim().isEmpty || !mounted) {
        // Restore draft text so user doesn't lose their message
        _composerController.text = text;
        return;
      }
      ws = chosen;
      await widget.workspaceService.selectWorkspace(ws);
    }

    final override = widget.settingsService.settings.executableOverrideFor(
      widget.defaultProfile.id,
    );
    final controller = widget.sessionManager.createSession(
      profile: widget.defaultProfile,
      workspacePath: ws,
      executableOverride: override,
      // M1 does not have the M2 approval bar UI yet; fail safely rather than hanging.
      autoCancelPermissions: true,
    );
    await controller.sendPrompt(text);
  }

  void _openSettings() {
    if (_paletteOpen) {
      setState(() => _paletteOpen = false);
    }
    unawaited(
      SettingsDialog.show(
        context,
        settingsService: widget.settingsService,
        detection: _detection,
        onRecheckAgent: _detectAgent,
      ),
    );
  }

  Map<ShortcutActivator, VoidCallback> _buildShortcuts() {
    final isMac = Platform.isMacOS;
    SingleActivator primary(LogicalKeyboardKey key) =>
        SingleActivator(key, meta: isMac, control: !isMac);

    return <ShortcutActivator, VoidCallback>{
      primary(LogicalKeyboardKey.keyK): _togglePalette,
      primary(LogicalKeyboardKey.keyN): _startNewSessionView,
      primary(LogicalKeyboardKey.keyB): _toggleSidebar,
      primary(LogicalKeyboardKey.keyJ): _toggleContextPanel,
      primary(LogicalKeyboardKey.period): _stopActiveTurn,
      primary(LogicalKeyboardKey.keyL): _focusComposer,
      primary(LogicalKeyboardKey.comma): _openSettings,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final shellContent = CallbackShortcuts(
      bindings: _buildShortcuts(),
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.bgCanvas,
          body: ListenableBuilder(
            listenable: Listenable.merge([
              widget.sessionManager,
              widget.workspaceService,
              widget.settingsService,
            ]),
            builder: (context, _) {
              final activeSession = widget.sessionManager.activeSession;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Column(
                    children: [
                      _buildTitleBar(activeSession, colors),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            _lastShellWidth = constraints.maxWidth;
                            final width = constraints.maxWidth;
                            final floatPanels =
                                width < _dockSinglePanelMinWidth ||
                                (_sidebarOpen &&
                                    _contextPanelOpen &&
                                    width < _dockBothPanelsMinWidth);
                            final logPanelWidth =
                                (width - 48).clamp(
                                  240.0,
                                  ContextPanel.expandedWidth,
                                );

                            final centerContent = AnimatedSwitcher(
                              duration: PolyglotMotion.normal(context),
                              switchInCurve: PolyglotMotion.easeOut,
                              switchOutCurve: Curves.easeInCubic,
                              layoutBuilder: (currentChild, previousChildren) =>
                                  Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ...previousChildren,
                                      ?currentChild,
                                    ],
                                  ),
                              child: activeSession == null
                                  ? EmptyStateView(
                                      key: const ValueKey<String>('__empty__'),
                                      composerController: _composerController,
                                      composerFocusNode: _composerFocusNode,
                                      agentName: widget.defaultProfile.name,
                                      workspacePath: widget
                                          .workspaceService
                                          .activeWorkspacePath,
                                      recentWorkspaces: widget.workspaceService
                                          .recentWorkspaces(limit: 3),
                                      detection: _detection,
                                      isDetecting: _isDetecting,
                                      showAutoDetectStrip: !widget
                                          .settingsService
                                          .settings
                                          .hasCompletedFirstRun,
                                      onSelectWorkspace: (path) =>
                                          unawaited(_selectWorkspace(path)),
                                      onSubmitPrompt: (text) => unawaited(
                                        _submitFromEmptyState(text),
                                      ),
                                      onRetryDetect: () =>
                                          unawaited(_detectAgent()),
                                      onOpenSettings: _openSettings,
                                      onOpenLog: _openLogPanel,
                                      onDismissStrip: () => unawaited(
                                        widget.settingsService
                                            .markFirstRunCompleted(),
                                      ),
                                    )
                                  : TranscriptView(
                                      key: ValueKey<String>(
                                        activeSession.state.id,
                                      ),
                                      controller: activeSession,
                                      composerController: _composerController,
                                      composerFocusNode: _composerFocusNode,
                                      recentWorkspaces: widget.workspaceService
                                          .recentWorkspaces(limit: 3),
                                      onOpenLog: _openLogPanel,
                                      onRetryConnect: () =>
                                          unawaited(activeSession.connect()),
                                    ),
                            );

                            final sidebar = SidebarPanel(
                              isOpen: _sidebarOpen,
                              sessionManager: widget.sessionManager,
                              elevatedOverlay: floatPanels,
                              onNewSession: () {
                                _startNewSessionView();
                                if (floatPanels) {
                                  setState(() => _sidebarOpen = false);
                                }
                              },
                              onSelectSession: (id) {
                                widget.sessionManager.selectSession(id);
                                if (floatPanels) {
                                  setState(() => _sidebarOpen = false);
                                }
                              },
                              onCloseSession: (id) => unawaited(
                                widget.sessionManager.closeSession(id),
                              ),
                              onOpenSettings: _openSettings,
                            );

                            final contextPanel = ContextPanel(
                              isOpen: _contextPanelOpen,
                              logBuffer: widget.logBuffer,
                              width: logPanelWidth,
                              elevatedOverlay: floatPanels,
                            );

                            if (!floatPanels) {
                              return Row(
                                children: [
                                  sidebar,
                                  Expanded(child: centerContent),
                                  contextPanel,
                                ],
                              );
                            }

                            final anyOverlayOpen =
                                _sidebarOpen || _contextPanelOpen;
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                centerContent,
                                if (anyOverlayOpen)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => setState(() {
                                        _sidebarOpen = false;
                                        _contextPanelOpen = false;
                                      }),
                                      child: ColoredBox(
                                        color: Colors.black.withValues(
                                          alpha: context.isDark ? 0.34 : 0.14,
                                        ),
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  top: 0,
                                  bottom: 0,
                                  left: 0,
                                  child: sidebar,
                                ),
                                Positioned(
                                  top: 0,
                                  bottom: 0,
                                  right: 0,
                                  child: contextPanel,
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  CommandPaletteOverlay(
                    isOpen: _paletteOpen,
                    registry: widget.commandRegistry,
                    onDismiss: ({required bool restoreFocus}) =>
                        _dismissPalette(restoreComposerFocus: restoreFocus),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    if (!DesktopWindow.isSupported) return shellContent;
    return DragToResizeArea(
      resizeEdgeSize: 4,
      enableResizeEdges: _isMaximized ? const [] : null,
      child: shellContent,
    );
  }

  Widget _buildTitleBar(
    SessionController? activeSession,
    PolyglotColors colors,
  ) {
    if (activeSession == null) {
      return PolyglotTitleBar(
        isSidebarOpen: _sidebarOpen,
        isContextPanelOpen: _contextPanelOpen,
        isPaletteOpen: _paletteOpen,
        isMaximized: _isMaximized,
        onToggleSidebar: _toggleSidebar,
        onToggleContextPanel: _toggleContextPanel,
        onOpenPalette: _togglePalette,
      );
    }

    return ListenableBuilder(
      listenable: activeSession,
      builder: (context, _) {
        final state = activeSession.state;
        final statusColor = switch (state.activityState) {
          AgentActivityState.thinking ||
          AgentActivityState.talking ||
          AgentActivityState.working => colors.accentPrimary,
          AgentActivityState.needsPermission => colors.accentSecondary,
          AgentActivityState.error => colors.statusDanger,
          AgentActivityState.done => colors.statusOk,
          AgentActivityState.idle => colors.statusOk,
        };
        return PolyglotTitleBar(
          isSidebarOpen: _sidebarOpen,
          isContextPanelOpen: _contextPanelOpen,
          isPaletteOpen: _paletteOpen,
          isMaximized: _isMaximized,
          onToggleSidebar: _toggleSidebar,
          onToggleContextPanel: _toggleContextPanel,
          onOpenPalette: _togglePalette,
          sessionTitle: state.title ?? 'New session',
          statusColor: statusColor,
          isBusy: state.isBusy,
        );
      },
    );
  }
}
