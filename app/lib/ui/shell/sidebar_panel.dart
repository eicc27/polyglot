import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../services/command_registry.dart';
import '../../session/agent_state_event.dart';
import '../../session/session_controller.dart';
import '../../session/transcript_models.dart';
import '../design/polyglot_icons.dart';
import '../design/polyglot_theme.dart';
import '../design/primitives.dart';

/// Collapsible left Sessions sidebar frame (collapsed by default per UI_SPEC).
final class SidebarPanel extends StatelessWidget {
  const SidebarPanel({
    super.key,
    required this.isOpen,
    required this.sessionManager,
    required this.onNewSession,
    required this.onSelectSession,
    required this.onCloseSession,
    required this.onOpenSettings,
    this.width = expandedWidth,
    this.isResizing = false,
    this.elevatedOverlay = false,
  });

  static const double expandedWidth = 236;
  static const double minWidth = 180;
  static const double maxWidth = 420;

  final bool isOpen;
  final SessionManager sessionManager;
  final VoidCallback onNewSession;
  final ValueChanged<String> onSelectSession;
  final ValueChanged<String> onCloseSession;
  final VoidCallback onOpenSettings;
  final double width;
  final bool isResizing;
  final bool elevatedOverlay;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ClipRect(
      child: AnimatedContainer(
        duration: isResizing ? Duration.zero : PolyglotMotion.normal(context),
        curve: PolyglotMotion.easeOut,
        width: isOpen ? width : 0,
        child: OverflowBox(
          // Anchor on the right edge so collapsing slides the sidebar smoothly
          // off the left edge of the window instead of cropping from the right.
          alignment: Alignment.topRight,
          minWidth: width,
          maxWidth: width,
          child: ExcludeFocus(
            excluding: !isOpen,
            child: IgnorePointer(
              ignoring: !isOpen,
              child: AnimatedOpacity(
                opacity: isOpen ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: Container(
                  width: width,
                  decoration: BoxDecoration(
                    color: colors.bgSubtle,
                    border: Border(
                      right: BorderSide(color: colors.borderSubtle),
                    ),
                    boxShadow: elevatedOverlay
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              offset: const Offset(6, 0),
                              blurRadius: 24,
                              spreadRadius: -4,
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
                        child: _NewSessionButton(onTap: onNewSession),
                      ),
                      Expanded(
                        child: ListenableBuilder(
                          listenable: sessionManager,
                          builder: (context, _) {
                            final sessions = sessionManager.sessions;
                            if (sessions.isEmpty) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 14,
                                ),
                                child: Text(
                                  'No active sessions yet.',
                                  style: PolyglotTypography.uiLabel(
                                    colors.textMuted,
                                    size: 12,
                                    weight: FontWeight.w400,
                                  ),
                                ),
                              );
                            }

                            // Group sessions by workspace directory basename
                            final grouped = <String, List<SessionController>>{};
                            for (final controller in sessions) {
                              final wsKey = p.normalize(
                                controller.state.workspacePath,
                              );
                              grouped
                                  .putIfAbsent(wsKey, () => [])
                                  .add(controller);
                            }

                            return ListView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              children: [
                                for (final MapEntry(:key, :value)
                                    in grouped.entries) ...[
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      8,
                                      10,
                                      4,
                                    ),
                                    child: Text(
                                      _workspaceHeader(key),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PolyglotTypography.monoBadge(
                                        colors.accentSecondary,
                                        size: 10,
                                      ),
                                    ),
                                  ),
                                  for (final controller in value)
                                    _SidebarSessionRow(
                                      controller: controller,
                                      isSelected:
                                          controller.state.id ==
                                          sessionManager.activeSessionId,
                                      onTap: () =>
                                          onSelectSession(controller.state.id),
                                      onClose: () =>
                                          onCloseSession(controller.state.id),
                                    ),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: colors.borderSubtle,
                      ),
                      SizedBox(
                        height: 37,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: _SettingsFooterButton(onTap: onOpenSettings),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _workspaceHeader(String path) {
    final base = p.basename(path);
    return (base.isNotEmpty ? base : path).toUpperCase();
  }
}

final class _NewSessionButton extends StatefulWidget {
  const _NewSessionButton({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_NewSessionButton> createState() => _NewSessionButtonState();
}

final class _NewSessionButtonState extends State<_NewSessionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(8);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.bgElevated,
                  borderRadius: radius,
                  border: Border.all(color: colors.borderSubtle),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _hovered ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.bgHover,
                    borderRadius: radius,
                    border: Border.all(color: colors.borderStrong),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 15,
                    child: Center(
                      child: Icon(
                        PolyglotIcons.newSession,
                        size: 14,
                        color: colors.accentPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'New session',
                      style: PolyglotTypography.uiLabel(
                        colors.textPrimary,
                        size: 12.5,
                      ),
                    ),
                  ),
                  Text(
                    DefaultShortcuts.newSession.platformLabel,
                    style: PolyglotTypography.monoBadge(
                      colors.textMuted,
                      size: 10.5,
                      weight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _SidebarSessionRow extends StatefulWidget {
  const _SidebarSessionRow({
    required this.controller,
    required this.isSelected,
    required this.onTap,
    required this.onClose,
  });

  final SessionController controller;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  State<_SidebarSessionRow> createState() => _SidebarSessionRowState();
}

final class _SidebarSessionRowState extends State<_SidebarSessionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(7);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final title = state.title ?? _fallbackTitle(state);
        final dotColor = switch (state.activityState) {
          AgentActivityState.thinking ||
          AgentActivityState.talking ||
          AgentActivityState.working => colors.accentPrimary,
          AgentActivityState.needsPermission => colors.accentSecondary,
          AgentActivityState.error => colors.statusDanger,
          AgentActivityState.done => colors.statusOk,
          AgentActivityState.idle => colors.textMuted,
        };

        return Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: widget.isSelected
                            ? colors.bgAccentSubtle
                            : Colors.transparent,
                        borderRadius: radius,
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: _hovered && !widget.isSelected ? 1.0 : 0.0,
                      duration: PolyglotMotion.fast(context),
                      curve: PolyglotMotion.easeOut,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.bgHover,
                          borderRadius: radius,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 15,
                          child: Center(
                            child: StatusDot(
                              color: dotColor,
                              size: 6,
                              pulsing: state.isBusy,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PolyglotTypography.uiLabel(
                              widget.isSelected
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                              size: 12,
                              weight: widget.isSelected
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (_hovered)
                          GestureDetector(
                            onTap: widget.onClose,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Icon(
                                PolyglotIcons.close,
                                size: 13,
                                color: colors.textMuted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _fallbackTitle(SessionSnapshot state) {
    for (final entry in state.entries) {
      if (entry is UserPromptEntry) {
        return entry.text.replaceAll('\n', ' ');
      }
    }
    return 'New session';
  }
}

final class _SettingsFooterButton extends StatefulWidget {
  const _SettingsFooterButton({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_SettingsFooterButton> createState() => _SettingsFooterButtonState();
}

final class _SettingsFooterButtonState extends State<_SettingsFooterButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(7);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _hovered ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.bgHover,
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 15,
                    child: Center(
                      child: Icon(
                        PolyglotIcons.settings,
                        size: 15,
                        color: _hovered
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Settings',
                    style: PolyglotTypography.uiLabel(
                      _hovered ? colors.textPrimary : colors.textSecondary,
                      size: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
