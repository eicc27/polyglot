import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../infra/desktop_window.dart';
import '../../services/command_registry.dart';
import '../design/polyglot_icons.dart';
import '../design/polyglot_theme.dart';
import '../design/primitives.dart';

/// Custom integrated `40px` desktop title bar with native caption controls
/// and mathematically centered window title.
final class PolyglotTitleBar extends StatelessWidget {
  const PolyglotTitleBar({
    super.key,
    required this.isSidebarOpen,
    required this.isContextPanelOpen,
    required this.isPaletteOpen,
    required this.isMaximized,
    required this.onToggleSidebar,
    required this.onToggleContextPanel,
    required this.onOpenPalette,
    this.sessionTitle,
    this.statusColor,
    this.isBusy = false,
  });

  static const double height = 40;

  final bool isSidebarOpen;
  final bool isContextPanelOpen;
  final bool isPaletteOpen;
  final bool isMaximized;
  final VoidCallback onToggleSidebar;
  final VoidCallback onToggleContextPanel;
  final VoidCallback onOpenPalette;
  final String? sessionTitle;
  final Color? statusColor;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final brightness = Theme.of(context).brightness;
    final isMac = !Platform.isWindows && Platform.isMacOS;
    final showWindowsCaptions = DesktopWindow.isSupported && !isMac;

    return Container(
      height: PolyglotTitleBar.height,
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        border: Border(bottom: BorderSide(color: colors.borderSubtle)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final rightRailWidth = showWindowsCaptions ? 270.0 : 136.0;
          final leftRailWidth = isMac ? 124.0 : 64.0;
          final symmetricClearance =
              rightRailWidth > leftRailWidth ? rightRailWidth : leftRailWidth;
          final canTrueCenter =
              constraints.maxWidth - (symmetricClearance * 2) >= 140;

          return Stack(
            fit: StackFit.expand,
            children: [
              // Entire background is draggable, supports double-click maximize
              // and Windows system menu on right-click.
              Positioned.fill(
                child: DragToMoveArea(
                  window: DesktopWindow.current,
                  child: const ColoredBox(color: Colors.transparent),
                ),
              ),
              if (canTrueCenter)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: symmetricClearance,
                      ),
                      child: Center(child: _buildTitleCenter(colors)),
                    ),
                  ),
                ),
              Row(
                children: [
                  // macOS reserves left clearance for native traffic lights.
                  SizedBox(width: isMac ? 74 : 10),
                  PolyglotIconButton(
                    icon: PolyglotIcons.sidebar,
                    tooltip:
                        'Toggle sidebar (${DefaultShortcuts.toggleSidebar.platformLabel})',
                    active: isSidebarOpen,
                    onPressed: onToggleSidebar,
                  ),
                  if (canTrueCenter)
                    const Spacer()
                  else
                    Expanded(
                      child: IgnorePointer(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Center(child: _buildTitleCenter(colors)),
                        ),
                      ),
                    ),
                  _PalettePillButton(
                    active: isPaletteOpen,
                    onTap: onOpenPalette,
                  ),
                  const SizedBox(width: 6),
                  PolyglotIconButton(
                    icon: PolyglotIcons.contextPanel,
                    tooltip:
                        'Toggle Log panel (${DefaultShortcuts.toggleContextPanel.platformLabel})',
                    active: isContextPanelOpen,
                    onPressed: onToggleContextPanel,
                  ),
                  SizedBox(width: showWindowsCaptions ? 8 : 12),
                  if (showWindowsCaptions) ...[
                    SizedBox(
                      height: PolyglotTitleBar.height,
                      child: WindowCaptionButton.minimize(
                        brightness: brightness,
                        onPressed: () {
                          final w = DesktopWindow.current;
                          if (w == null) return;
                          if (w.isMinimized) {
                            w.restore();
                          } else {
                            w.minimize();
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      height: PolyglotTitleBar.height,
                      child: MaximizeButtonArea(
                        child: isMaximized
                            ? WindowCaptionButton.unmaximize(
                                brightness: brightness,
                                onPressed: () =>
                                    DesktopWindow.current?.unmaximize(),
                              )
                            : WindowCaptionButton.maximize(
                                brightness: brightness,
                                onPressed: () =>
                                    DesktopWindow.current?.maximize(),
                              ),
                      ),
                    ),
                    SizedBox(
                      height: PolyglotTitleBar.height,
                      child: WindowCaptionButton.close(
                        brightness: brightness,
                        onPressed: () => DesktopWindow.current?.close(),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTitleCenter(PolyglotColors colors) {
    final title = sessionTitle;
    if (title == null || title.isEmpty) {
      return Text(
        'Polyglot',
        style: PolyglotTypography.heading(colors.textPrimary, size: 14.5),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (statusColor != null) ...[
          StatusDot(color: statusColor!, size: 7, pulsing: isBusy),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PolyglotTypography.uiLabel(colors.textPrimary, size: 12.5),
          ),
        ),
      ],
    );
  }
}

final class _PalettePillButton extends StatefulWidget {
  const _PalettePillButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  State<_PalettePillButton> createState() => _PalettePillButtonState();
}

final class _PalettePillButtonState extends State<_PalettePillButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(6);
    final showHover = _hovered && !widget.active;

    return Tooltip(
      message:
          'Command palette (${DefaultShortcuts.commandPalette.platformLabel})',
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
                    color: widget.active
                        ? colors.bgAccentSubtle
                        : colors.bgCanvas,
                    borderRadius: radius,
                    border: Border.all(
                      color: widget.active
                          ? colors.accentPrimary
                          : colors.borderSubtle,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: AnimatedOpacity(
                  opacity: showHover ? 1.0 : 0.0,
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      PolyglotIcons.search,
                      size: 12.5,
                      color: widget.active
                          ? colors.accentPrimary
                          : colors.textMuted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      DefaultShortcuts.commandPalette.platformLabel,
                      style: PolyglotTypography.monoBadge(
                        widget.active ? colors.accentPrimary : colors.textMuted,
                        size: 10.5,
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
  }
}
