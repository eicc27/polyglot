import 'dart:io';

import 'package:acp/acp.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../services/command_registry.dart';
import '../../../services/workspace_service.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';

/// Aerospace Composer supporting both prominent Hero (empty state) and Docked
/// (active transcript) presentations, with safe CJK IME submission handling.
final class ComposerBar extends StatefulWidget {
  const ComposerBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.heroMode,
    required this.agentName,
    required this.isAgentReady,
    required this.isBusy,
    required this.workspacePath,
    required this.recentWorkspaces,
    required this.onSubmit,
    required this.onStop,
    this.onSelectWorkspace,
    this.modelLabel,
    this.modelConfigOption,
    this.legacyModels,
    this.onSelectModel,
    this.contextUsed = 0,
    this.contextSize = 0,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool heroMode;
  final String agentName;
  final bool isAgentReady;
  final bool isBusy;
  final String? workspacePath;
  final List<WorkspaceEntry> recentWorkspaces;

  /// Null when in an active session whose workspace `cwd` is fixed.
  final ValueChanged<String>? onSelectWorkspace;
  final ValueChanged<String> onSubmit;
  final VoidCallback onStop;
  final String? modelLabel;
  final ConfigOption? modelConfigOption;
  final SessionModels? legacyModels;
  final ValueChanged<String>? onSelectModel;
  final int contextUsed;
  final int contextSize;

  @override
  State<ComposerBar> createState() => _ComposerBarState();
}

final class _ComposerBarState extends State<ComposerBar> {
  final GlobalKey _workspaceKey = GlobalKey();
  final GlobalKey _modelKey = GlobalKey();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(covariant ComposerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted && _focused != widget.focusNode.hasFocus) {
      setState(() => _focused = widget.focusNode.hasFocus);
    }
  }

  void _onTextChange() {
    if (mounted) setState(() {});
  }

  void _submitIfReady() {
    if (widget.isBusy) return;
    final text = widget.controller.text.trim();
    if (text.isEmpty) return;
    widget.controller.clear();
    widget.onSubmit(text);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter) return KeyEventResult.ignored;

    // CJK IME safety: if an IME composition range is active, let Enter commit
    // the candidate text instead of submitting the prompt.
    final composing = widget.controller.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }

    final isShift = HardwareKeyboard.instance.isShiftPressed;
    if (isShift) {
      return KeyEventResult.ignored; // Insert newline naturally
    }

    _submitIfReady();
    return KeyEventResult.handled;
  }

  Future<void> _showWorkspaceMenu() async {
    final onSelect = widget.onSelectWorkspace;
    if (onSelect == null) return;
    final renderBox =
        _workspaceKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final colors = context.colors;
    final rows = <Widget>[];
    if (widget.recentWorkspaces.isNotEmpty) {
      rows.add(_MenuSectionHeader(label: 'RECENT WORKSPACES'));
      for (final ws in widget.recentWorkspaces) {
        final isSelected = _samePath(ws.path, widget.workspacePath);
        rows.add(
          _AnchoredMenuItem(
            selected: isSelected,
            onTap: () => Navigator.of(context).pop<String>(ws.path),
            child: Row(
              children: [
                Icon(
                  PolyglotIcons.folder,
                  size: 14,
                  color: isSelected
                      ? colors.accentPrimary
                      : colors.accentSecondary,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ws.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.uiLabel(
                          colors.textPrimary,
                          size: 12.5,
                          weight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      Text(
                        ws.path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.mono(
                          colors.textMuted,
                          size: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      PolyglotIcons.check,
                      size: 14,
                      color: colors.accentPrimary,
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Divider(height: 1, thickness: 1, color: colors.borderSubtle),
        ),
      );
    }

    rows.add(
      _AnchoredMenuItem(
        onTap: () => Navigator.of(context).pop<String>('__browse__'),
        child: Row(
          children: [
            Icon(
              PolyglotIcons.newSession,
              size: 14,
              color: colors.textSecondary,
            ),
            const SizedBox(width: 9),
            Text(
              'Open another folder…',
              style: PolyglotTypography.uiLabel(colors.textPrimary, size: 12.5),
            ),
          ],
        ),
      ),
    );

    final selected = await _showAnchoredMenu<String>(
      context: context,
      triggerBox: renderBox,
      preferAbove: !widget.heroMode,
      minWidth: 288,
      maxWidth: 348,
      children: rows,
    );

    if (selected == null || !mounted) return;
    if (selected == '__browse__') {
      final chosen = await getDirectoryPath(
        initialDirectory: widget.workspacePath,
        confirmButtonText: 'Select Workspace',
      );
      if (chosen != null && chosen.trim().isNotEmpty) {
        onSelect(chosen);
      }
      return;
    }
    onSelect(selected);
  }

  Future<void> _showModelMenu() async {
    final onSelect = widget.onSelectModel;
    final options = _availableModelChoices();
    if (onSelect == null || options.isEmpty) return;

    final renderBox =
        _modelKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final colors = context.colors;

    final selected = await _showAnchoredMenu<String>(
      context: context,
      triggerBox: renderBox,
      preferAbove: !widget.heroMode,
      minWidth: 248,
      maxWidth: 320,
      children: [
        _MenuSectionHeader(label: 'MODEL · ${widget.agentName.toUpperCase()}'),
        for (final (id, name, isCurrent) in options)
          _AnchoredMenuItem(
            selected: isCurrent,
            onTap: () => Navigator.of(context).pop<String>(id),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.uiLabel(
                      colors.textPrimary,
                      size: 12.5,
                      weight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (isCurrent)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      PolyglotIcons.check,
                      size: 14,
                      color: colors.accentPrimary,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );

    if (selected != null) {
      onSelect(selected);
    }
  }

  List<(String id, String name, bool current)> _availableModelChoices() {
    final opt = widget.modelConfigOption;
    if (opt != null && opt.options.isNotEmpty) {
      return [
        for (final choice in opt.options)
          (choice.value, choice.name, choice.value == opt.currentValue),
      ];
    }
    final legacy = widget.legacyModels;
    if (legacy != null && legacy.availableModels.isNotEmpty) {
      return [
        for (final model in legacy.availableModels)
          (model.modelId, model.name, model.modelId == legacy.currentModelId),
      ];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final canSend = widget.controller.text.trim().isNotEmpty && !widget.isBusy;
    final radius = BorderRadius.circular(widget.heroMode ? 16 : 13);

    final heroShadows = widget.heroMode
        ? (isDark
              ? [
                  BoxShadow(
                    color: colors.accentPrimary.withValues(alpha: 0.11),
                    blurRadius: 34,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.42),
                    offset: const Offset(0, 14),
                    blurRadius: 32,
                    spreadRadius: -8,
                  ),
                ]
              : [
                  BoxShadow(
                    color: const Color(0xFF403324).withValues(alpha: 0.09),
                    offset: const Offset(0, 12),
                    blurRadius: 30,
                    spreadRadius: -6,
                  ),
                  BoxShadow(
                    color: colors.accentPrimary.withValues(alpha: 0.05),
                    offset: const Offset(0, 2),
                    blurRadius: 10,
                  ),
                ])
        : const <BoxShadow>[];

    // Base themed card stays static for instant 0 ms theme switching; only the
    // focus accent border fades smoothly via AnimatedOpacity.
    final composerCard = Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.bgElevated,
              borderRadius: radius,
              border: Border.all(
                color: colors.borderStrong,
                width: widget.heroMode ? 1.15 : 1.0,
              ),
              boxShadow: heroShadows,
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _focused ? 1.0 : 0.0,
              duration: PolyglotMotion.fast(context),
              curve: PolyglotMotion.easeOut,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: colors.accentPrimary.withValues(
                      alpha: isDark ? 0.48 : 0.45,
                    ),
                    width: widget.heroMode ? 1.25 : 1.1,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: widget.heroMode
              ? const EdgeInsets.fromLTRB(18, 18, 18, 14)
              : const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: widget.heroMode
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTextField(colors, minLines: 2, maxLines: 7),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(child: _buildAgentModelChip(colors)),
                              const SizedBox(width: 8),
                              Flexible(child: _buildWorkspaceChip(colors)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Shift+Enter newline',
                          style: PolyglotTypography.monoBadge(
                            colors.textMuted,
                            size: 10.5,
                            weight: FontWeight.w400,
                          ),
                        ),
                        const SizedBox(width: 10),
                        _buildActionButton(colors, canSend: canSend),
                      ],
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: _buildTextField(
                          colors,
                          minLines: 1,
                          maxLines: 6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _buildActionButton(colors, canSend: canSend),
                  ],
                ),
        ),
      ],
    );

    if (widget.heroMode) {
      return composerCard;
    }

    // Active transcript mode: quiet chip row tucked flush underneath composer
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        composerCard,
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: _buildAgentModelChip(colors, compact: true),
                  ),
                  const SizedBox(width: 8),
                  Flexible(child: _buildWorkspaceChip(colors, compact: true)),
                ],
              ),
            ),
            if (widget.contextSize > 0) ...[
              const SizedBox(width: 12),
              Text(
                '${_formatTokenCount(widget.contextUsed)} / ${_formatTokenCount(widget.contextSize)}',
                style: PolyglotTypography.monoBadge(
                  colors.textMuted,
                  size: 11,
                  weight: FontWeight.w400,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildTextField(
    PolyglotColors colors, {
    required int minLines,
    required int maxLines,
  }) => Focus(
    onKeyEvent: _handleKeyEvent,
    child: TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      style: PolyglotTypography.body(
        colors.textPrimary,
        size: widget.heroMode ? 15 : 14,
      ),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: widget.isBusy
            ? 'Agent is responding…'
            : (widget.heroMode
                  ? 'Describe a feature, inspect a repo, or start a conversation…'
                  : 'Follow up… (Shift+Enter for newline)'),
        hintStyle: PolyglotTypography.body(
          widget.heroMode ? colors.textSecondary : colors.textMuted,
          size: widget.heroMode ? 15 : 14,
        ),
      ),
    ),
  );

  Widget _buildAgentModelChip(PolyglotColors colors, {bool compact = false}) {
    final hasModelChoices =
        widget.onSelectModel != null && _availableModelChoices().isNotEmpty;
    final modelText = widget.modelLabel;
    return PolyglotChip(
      key: _modelKey,
      onTap: hasModelChoices ? _showModelMenu : null,
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 9, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      borderRadius: compact ? 7 : 9,
      backgroundColor: compact ? colors.bgSubtle : colors.bgHover,
      borderColor: compact ? colors.borderSubtle : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!compact) ...[
            StatusDot(
              color: widget.isAgentReady ? colors.statusOk : colors.textMuted,
              size: 6,
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              widget.agentName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PolyglotTypography.uiLabel(
                compact ? colors.textSecondary : colors.textPrimary,
                size: compact ? 11.5 : 12.5,
              ),
            ),
          ),
          if (modelText != null && modelText.isNotEmpty) ...[
            Text(
              ' · ',
              style: PolyglotTypography.uiLabel(
                colors.textMuted,
                size: compact ? 11.5 : 12.5,
              ),
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  modelText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PolyglotTypography.uiLabel(
                    colors.textSecondary,
                    size: compact ? 11.5 : 12.5,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
            ),
          ],
          if (hasModelChoices) ...[
            const SizedBox(width: 4),
            Icon(PolyglotIcons.chevronDown, size: 14, color: colors.textMuted),
          ],
        ],
      ),
    );
  }

  Widget _buildWorkspaceChip(PolyglotColors colors, {bool compact = false}) {
    final ws = widget.workspacePath;
    final interactive = widget.onSelectWorkspace != null;
    final label = (ws != null && ws.isNotEmpty)
        ? (p.basename(p.normalize(ws)).isNotEmpty
              ? p.basename(p.normalize(ws))
              : ws)
        : 'Choose folder…';

    final chip = PolyglotChip(
      key: _workspaceKey,
      onTap: interactive ? _showWorkspaceMenu : null,
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      borderRadius: compact ? 7 : 9,
      backgroundColor: compact ? colors.bgSubtle : colors.bgHover,
      borderColor: compact ? colors.borderSubtle : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            PolyglotIcons.folder,
            size: compact ? 12.5 : 13.5,
            color: colors.accentSecondary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PolyglotTypography.uiLabel(
                  compact ? colors.textSecondary : colors.textPrimary,
                  size: compact ? 11.5 : 12.5,
                ),
              ),
            ),
          ),
          if (interactive) ...[
            const SizedBox(width: 3),
            Icon(PolyglotIcons.chevronDown, size: 14, color: colors.textMuted),
          ],
        ],
      ),
    );

    if (interactive) return chip;
    return Tooltip(
      message:
          '${ws ?? label} · ${DefaultShortcuts.newSession.platformLabel} to start in another folder',
      child: chip,
    );
  }

  Widget _buildActionButton(PolyglotColors colors, {required bool canSend}) {
    if (widget.isBusy) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onStop,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: colors.bgHover,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: colors.borderStrong),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PolyglotIcons.stop, size: 13, color: colors.statusDanger),
                const SizedBox(width: 5),
                Text(
                  'Stop',
                  style: PolyglotTypography.uiLabel(
                    colors.textPrimary,
                    size: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final radius = BorderRadius.circular(10);
    return MouseRegion(
      cursor: canSend ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: canSend ? _submitIfReady : null,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.bgHover,
                  borderRadius: radius,
                  border: Border.all(color: colors.borderSubtle),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: canSend ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.accentPrimary,
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                PolyglotIcons.send,
                size: 16,
                color: canSend ? colors.accentOnPrimary : colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _samePath(String a, String? b) {
    if (b == null) return false;
    final na = p.normalize(a);
    final nb = p.normalize(b);
    return Platform.isWindows ? na.toLowerCase() == nb.toLowerCase() : na == nb;
  }

  static String _formatTokenCount(int count) {
    if (count >= 1000000) {
      final m = count / 1000000;
      return '${m == m.roundToDouble() ? m.toInt() : m.toStringAsFixed(1)}M';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return '$count';
  }
}

/// Shows an aerospace-styled popover anchored cleanly above or below [triggerBox]
/// with zero overlap on the trigger chip and calibrated entrance motion.
Future<T?> _showAnchoredMenu<T>({
  required BuildContext context,
  required RenderBox triggerBox,
  required bool preferAbove,
  required double minWidth,
  required double maxWidth,
  required List<Widget> children,
}) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final triggerTopLeft = triggerBox.localToGlobal(
    Offset.zero,
    ancestor: overlay,
  );
  final triggerRect = triggerTopLeft & triggerBox.size;
  final screenSize = overlay.size;
  const edgeMargin = 12.0;
  const gap = 8.0;

  final openAbove =
      preferAbove || (screenSize.height - triggerRect.bottom < 220);
  final left = triggerRect.left.clamp(
    edgeMargin,
    (screenSize.width - maxWidth - edgeMargin).clamp(
      edgeMargin,
      double.infinity,
    ),
  );
  final availableHeight = openAbove
      ? (triggerRect.top - gap - edgeMargin).clamp(120.0, 360.0)
      : (screenSize.height - triggerRect.bottom - gap - edgeMargin).clamp(
          120.0,
          360.0,
        );

  final duration = PolyglotMotion.fast(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss menu',
    barrierColor: Colors.transparent,
    transitionDuration: duration,
    pageBuilder: (dialogContext, _, _) {
      final colors = dialogContext.colors;
      final isDark = dialogContext.isDark;
      return Stack(
        children: [
          Positioned(
            left: left,
            top: openAbove ? null : triggerRect.bottom + gap,
            bottom: openAbove
                ? screenSize.height - triggerRect.top + gap
                : null,
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: minWidth,
                  maxWidth: maxWidth,
                  maxHeight: availableHeight,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.bgElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.borderStrong),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.44 : 0.14,
                        ),
                        offset: Offset(0, openAbove ? -8 : 10),
                        blurRadius: 28,
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (dialogContext, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: PolyglotMotion.easeOut,
      );
      final slideStart = openAbove ? const Offset(0, 6) : const Offset(0, -6);
      return FadeTransition(
        opacity: curved,
        child: AnimatedBuilder(
          animation: curved,
          builder: (context, inner) {
            final dy = slideStart.dy * (1 - curved.value);
            return Transform.translate(offset: Offset(0, dy), child: inner);
          },
          child: child,
        ),
      );
    },
  );
}

final class _MenuSectionHeader extends StatelessWidget {
  const _MenuSectionHeader({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
    child: Text(
      label,
      style: PolyglotTypography.mono(
        context.colors.textMuted,
        size: 10,
        weight: FontWeight.w500,
      ),
    ),
  );
}

final class _AnchoredMenuItem extends StatefulWidget {
  const _AnchoredMenuItem({
    required this.child,
    required this.onTap,
    this.selected = false,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool selected;

  @override
  State<_AnchoredMenuItem> createState() => _AnchoredMenuItemState();
}

final class _AnchoredMenuItemState extends State<_AnchoredMenuItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: _hovered
                  ? colors.bgHover
                  : (widget.selected
                        ? colors.bgAccentSubtle.withValues(alpha: 0.5)
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(7),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
