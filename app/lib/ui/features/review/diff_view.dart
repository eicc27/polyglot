import 'dart:math' as math;

import 'package:diff_view/diff_view.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import '../preview/code_highlight_bridge.dart';

/// Minimum logical width required to render two-pane side-by-side Split diff.
const double kPolyglotDiffSplitMinWidth = 520.0;

/// Layout presentation mode for full-viewport [PolyglotDiffView].
enum PolyglotDiffDisplayMode {
  /// Single-column unified diff with both old and new line numbers.
  unified,

  /// Two-pane JetBrains-style side-by-side diff with curved ribbons.
  split,
}

/// Aerospace diff viewer powered by `diff_view 0.4.0` (JetBrains-style
/// `SideBySideDiff` with curved ribbons & `UnifiedDiff`, Myers diff, word-level
/// intraline highlights, unchanged-region folding, and shared `re_highlight`
/// syntax colors).
///
/// - Full viewport (`expandViewport: true`): interactive `UnifiedDiff` /
///   `SideBySideDiff` backed by one shared `DiffViewController` (so toggling
///   Unified ↔ Split preserves scroll position & folds instantaneously).
/// - Compact inline cards (`expandViewport: false`, e.g. Approval Bar & Tool
///   Rows): bounded-height preview using the same `TextDiff.compute` Myers diff
///   and shared `re_highlight` syntax coloring.
final class PolyglotDiffView extends StatefulWidget {
  const PolyglotDiffView({
    super.key,
    required this.displayPath,
    required this.newText,
    this.oldText,
    this.maxLines,
    this.showHeader = true,
    this.borderless = true,
    this.expandViewport = false,
    this.initialSplitView = false,
    this.mode,
    this.onModeChanged,
    this.showLayoutToggle = true,
    this.backgroundColor,
    this.onViewFullDiff,
  });

  final String displayPath;
  final String? oldText;
  final String newText;
  final int? maxLines;
  final bool showHeader;
  final bool borderless;
  final bool expandViewport;
  final bool initialSplitView;

  /// Optional controlled display mode (used when a parent such as `ReviewTab`
  /// renders its own `Unified | Split` toggle while `showHeader` is `false`).
  /// When `null`, [PolyglotDiffView] manages its own toggle state initialized
  /// from [initialSplitView].
  final PolyglotDiffDisplayMode? mode;

  /// Optional callback fired when the header's `Unified | Split` toggle changes.
  final ValueChanged<PolyglotDiffDisplayMode>? onModeChanged;

  final bool showLayoutToggle;
  final Color? backgroundColor;
  final VoidCallback? onViewFullDiff;

  @override
  State<PolyglotDiffView> createState() => _PolyglotDiffViewState();
}

final class _PolyglotDiffViewState extends State<PolyglotDiffView> {
  late PolyglotDiffDisplayMode _internalMode;
  bool _copied = false;
  DiffViewController? _controller;
  late TextDiff _computedDiff;
  int _addedCount = 0;
  int _removedCount = 0;
  (bool, int, int)? _diffThemeKey;
  DiffThemeData? _diffTheme;
  double? _lastDevicePixelRatio;
  bool _controllerInitialized = false;

  PolyglotDiffDisplayMode get _effectiveMode => widget.mode ?? _internalMode;

  void _setMode(PolyglotDiffDisplayMode next) {
    if (widget.mode == null && _internalMode != next) {
      setState(() => _internalMode = next);
    }
    widget.onModeChanged?.call(next);
  }

  DiffThemeData _resolveDiffTheme(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final key = (
      isDark,
      colors.bgCanvas.toARGB32(),
      colors.accentPrimary.toARGB32(),
    );
    final cached = _diffTheme;
    if (cached != null && _diffThemeKey == key) {
      return cached;
    }
    final next = PolyglotCodeHighlight.diffTheme(
      colors: colors,
      isDark: isDark,
    );
    _diffThemeKey = key;
    _diffTheme = next;
    return next;
  }

  @override
  void initState() {
    super.initState();
    _internalMode = widget.initialSplitView
        ? PolyglotDiffDisplayMode.split
        : PolyglotDiffDisplayMode.unified;
    _recomputeDiff();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = _resolveDiffTheme(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    if (!_controllerInitialized) {
      _lastDevicePixelRatio = dpr;
      _rebuildController(theme: theme, devicePixelRatio: dpr);
      _controllerInitialized = true;
    } else if (!identical(_controller?.resources.theme, theme) ||
        _lastDevicePixelRatio != dpr) {
      _lastDevicePixelRatio = dpr;
      _controller?.configure(theme: theme, devicePixelRatio: dpr);
    }
  }

  @override
  void didUpdateWidget(covariant PolyglotDiffView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.oldText != widget.oldText ||
        oldWidget.newText != widget.newText ||
        oldWidget.displayPath != widget.displayPath) {
      _recomputeDiff();
      final theme = _resolveDiffTheme(context);
      final dpr = MediaQuery.devicePixelRatioOf(context);
      _lastDevicePixelRatio = dpr;
      _rebuildController(theme: theme, devicePixelRatio: dpr);
    } else if (oldWidget.expandViewport != widget.expandViewport) {
      _controller?.textSelectionEnabled = widget.expandViewport;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _recomputeDiff() {
    final syntax = PolyglotCodeHighlight.diffSyntaxSpansFor(widget.displayPath);
    _computedDiff = TextDiff.compute(
      widget.oldText ?? '',
      widget.newText,
      path: widget.displayPath,
      syntax: syntax,
    );
    var added = 0;
    var removed = 0;
    for (final block in _computedDiff.document.blocks) {
      added += block.neu.end - block.neu.start;
      removed += block.old.end - block.old.start;
    }
    _addedCount = added;
    _removedCount = removed;
  }

  void _rebuildController({
    required DiffThemeData theme,
    required double devicePixelRatio,
  }) {
    _controller?.dispose();
    _controller = DiffViewController(
      document: _computedDiff.document,
      lines: _computedDiff.lines,
      theme: theme,
      captureNames: PolyglotCodeHighlight.diffCaptureNames,
      foldContext: 3,
      devicePixelRatio: devicePixelRatio,
      textSelectionEnabled: widget.expandViewport,
    );
  }

  Future<void> _copyNewText() async {
    await Clipboard.setData(ClipboardData(text: widget.newText));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = _resolveDiffTheme(context);
    final controller = _controller;
    final hasChanges = _computedDiff.document.blocks.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: widget.backgroundColor ?? colors.bgCanvas,
        borderRadius: BorderRadius.circular(9),
        border: widget.borderless
            ? null
            : Border.all(color: colors.borderSubtle.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final canSplit = constraints.maxWidth >= kPolyglotDiffSplitMinWidth;
          final effectiveMode = _effectiveMode;
          final useSplit =
              canSplit && effectiveMode == PolyglotDiffDisplayMode.split;

          return Column(
            mainAxisSize: widget.expandViewport
                ? MainAxisSize.max
                : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showHeader) ...[
                Container(
                  color: colors.bgSubtle,
                  padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
                  child: Row(
                    children: [
                      PolyglotFileIcon(
                        filePath: widget.displayPath,
                        size: 13.5,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          widget.displayPath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PolyglotTypography.monoBadge(
                            colors.textPrimary,
                            size: 11,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_addedCount > 0)
                        Text(
                          '+$_addedCount',
                          style: PolyglotTypography.monoBadge(
                            colors.statusOk,
                            size: 10.5,
                          ),
                        ),
                      if (_addedCount > 0 && _removedCount > 0)
                        const SizedBox(width: 5),
                      if (_removedCount > 0)
                        Text(
                          '-$_removedCount',
                          style: PolyglotTypography.monoBadge(
                            colors.statusDanger,
                            size: 10.5,
                          ),
                        ),
                      if (widget.expandViewport && widget.showLayoutToggle) ...[
                        const SizedBox(width: 8),
                        PolyglotDiffModeToggle(
                          mode: effectiveMode,
                          canSplit: canSplit,
                          onChanged: _setMode,
                        ),
                      ],
                      if (widget.onViewFullDiff != null) ...[
                        const SizedBox(width: 8),
                        PolyglotChip(
                          onTap: widget.onViewFullDiff,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          borderRadius: 5,
                          backgroundColor: colors.bgHover,
                          child: Text(
                            'Review',
                            style: PolyglotTypography.uiLabel(
                              colors.accentPrimary,
                              size: 10.5,
                            ),
                          ),
                        ),
                      ] else ...[
                        const SizedBox(width: 6),
                        PolyglotIconButton(
                          icon: _copied
                              ? PolyglotIcons.check
                              : PolyglotIcons.copy,
                          tooltip: _copied ? 'Copied' : 'Copy new content',
                          size: 13,
                          padding: const EdgeInsets.all(4),
                          color: _copied ? colors.statusOk : null,
                          onPressed: _copyNewText,
                        ),
                      ],
                    ],
                  ),
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.borderSubtle.withValues(alpha: 0.35),
                ),
              ],
              if (!hasChanges)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'No textual line changes.',
                    style: PolyglotTypography.mono(
                      colors.textMuted,
                      size: 11.5,
                    ),
                  ),
                )
              else if (widget.expandViewport && controller != null)
                Expanded(
                  child: useSplit
                      ? SideBySideDiff(
                          controller: controller,
                          theme: theme,
                          inlayBuilder: (_, _) => const SizedBox.shrink(),
                        )
                      : UnifiedDiff(
                          controller: controller,
                          theme: theme,
                          inlayBuilder: (_, _) => const SizedBox.shrink(),
                        ),
                )
              else if (controller != null)
                _CompactInlineDiffBody(
                  controller: controller,
                  theme: theme,
                  maxLines: widget.maxLines,
                  onViewFullDiff: widget.onViewFullDiff,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Bounded-height inline diff snippet used inside ApprovalBar & ToolCallRow,
/// powered by the same `diff_view 0.4.0` `UnifiedDiff` engine.
///
/// The embedded `UnifiedDiff` is non-interactive (`IgnorePointer` +
/// `ExcludeFocus`) so mouse-wheel & trackpad events scroll the surrounding chat
/// transcript smoothly instead of being captured by the compact card.
final class _CompactInlineDiffBody extends StatelessWidget {
  const _CompactInlineDiffBody({
    required this.controller,
    required this.theme,
    this.maxLines,
    this.onViewFullDiff,
  });

  final DiffViewController controller;
  final DiffThemeData theme;
  final int? maxLines;
  final VoidCallback? onViewFullDiff;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ListenableBuilder(
      listenable: controller.geometryChanges,
      builder: (context, _) {
        final geometry = controller.unifiedGeometry;
        final hiddenRows = geometry.hiddenSpans.fold<int>(
          0,
          (sum, span) => sum + span.length,
        );
        final visibleRows = math.max(
          1,
          geometry.rowCount - hiddenRows + geometry.hiddenSpans.length,
        );
        final limit = maxLines ?? 14;
        final shownRows = math.min(visibleRows, limit);
        final truncated = maxLines != null && visibleRows > maxLines!;
        final rawHeight = truncated
            ? (shownRows * geometry.lineHeight + 4.0)
            : (geometry.contentHeight + 4.0);
        final height = rawHeight.clamp(48.0, 280.0);
        final remaining = visibleRows - shownRows;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: height,
              child: ExcludeFocus(
                child: IgnorePointer(
                  child: UnifiedDiff(
                    controller: controller,
                    theme: theme,
                    inlayBuilder: (_, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            if (truncated)
              Container(
                color: colors.bgSubtle,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '… $remaining more ${remaining == 1 ? 'line' : 'lines'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.monoBadge(
                          colors.textMuted,
                          size: 10.5,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ),
                    if (onViewFullDiff != null) ...[
                      const SizedBox(width: 8),
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: onViewFullDiff,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'View full diff',
                                maxLines: 1,
                                softWrap: false,
                                style: PolyglotTypography.uiLabel(
                                  colors.accentPrimary,
                                  size: 11,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                PolyglotIcons.chevronRight,
                                size: 13,
                                color: colors.accentPrimary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Aerospace segmented `Unified | Split` diff mode toggle shared by
/// [PolyglotDiffView] and `ReviewTab`.
///
/// When [canSplit] is `false`, `Unified` is displayed as selected and `Split`
/// is dimmed and disabled with [disabledSplitTooltip].
final class PolyglotDiffModeToggle extends StatelessWidget {
  const PolyglotDiffModeToggle({
    super.key,
    required this.mode,
    required this.onChanged,
    this.canSplit = true,
    this.disabledSplitTooltip = 'Widen panel (≥520px) for Split diff',
  });

  final PolyglotDiffDisplayMode mode;
  final ValueChanged<PolyglotDiffDisplayMode> onChanged;
  final bool canSplit;
  final String disabledSplitTooltip;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effectiveSplit = canSplit && mode == PolyglotDiffDisplayMode.split;
    final splitOption = _SegOption(
      label: 'Split',
      selected: effectiveSplit,
      enabled: canSplit,
      onTap: canSplit ? () => onChanged(PolyglotDiffDisplayMode.split) : null,
    );

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.bgCanvas,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.borderSubtle.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegOption(
            label: 'Unified',
            selected: !effectiveSplit,
            enabled: true,
            onTap: () => onChanged(PolyglotDiffDisplayMode.unified),
          ),
          if (canSplit)
            splitOption
          else
            Tooltip(message: disabledSplitTooltip, child: splitOption),
        ],
      ),
    );
  }
}

final class _SegOption extends StatelessWidget {
  const _SegOption({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textColor = !enabled
        ? colors.textMuted.withValues(alpha: 0.42)
        : (selected ? colors.accentPrimary : colors.textMuted);

    return MouseRegion(
      cursor: enabled && onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? colors.bgAccentSubtle : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: PolyglotTypography.uiLabel(
              textColor,
              size: 10.5,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
