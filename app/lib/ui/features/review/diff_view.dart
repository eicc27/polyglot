import 'dart:math' as math;

import 'package:diff_view/diff_view.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import '../preview/code_highlight_bridge.dart';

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
    this.wrapLines = true,
    this.expandViewport = false,
    this.initialSplitView = false,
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
  final bool wrapLines;
  final bool expandViewport;
  final bool initialSplitView;
  final bool showLayoutToggle;
  final Color? backgroundColor;
  final VoidCallback? onViewFullDiff;

  @override
  State<PolyglotDiffView> createState() => _PolyglotDiffViewState();
}

final class _PolyglotDiffViewState extends State<PolyglotDiffView> {
  late bool _splitView;
  bool _copied = false;
  DiffViewController? _controller;
  late TextDiff _computedDiff;
  int _addedCount = 0;
  int _removedCount = 0;
  bool _lastIsDark = false;
  bool _controllerInitialized = false;

  @override
  void initState() {
    super.initState();
    _splitView = widget.initialSplitView;
    _recomputeDiff();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = context.isDark;
    if (!_controllerInitialized) {
      _lastIsDark = isDark;
      _rebuildController();
      _controllerInitialized = true;
    } else if (_lastIsDark != isDark) {
      _lastIsDark = isDark;
      _controller?.configure(
        theme: PolyglotCodeHighlight.diffTheme(
          colors: context.colors,
          isDark: isDark,
        ),
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      );
    }
  }

  @override
  void didUpdateWidget(covariant PolyglotDiffView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.oldText != widget.oldText ||
        oldWidget.newText != widget.newText ||
        oldWidget.displayPath != widget.displayPath) {
      _recomputeDiff();
      _rebuildController();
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

  void _rebuildController() {
    _controller?.dispose();
    final theme = PolyglotCodeHighlight.diffTheme(
      colors: context.colors,
      isDark: context.isDark,
    );
    _controller = DiffViewController(
      document: _computedDiff.document,
      lines: _computedDiff.lines,
      theme: theme,
      captureNames: PolyglotCodeHighlight.diffCaptureNames,
      foldContext: 3,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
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
    final isDark = context.isDark;
    final theme = PolyglotCodeHighlight.diffTheme(
      colors: colors,
      isDark: isDark,
    );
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
      child: Column(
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
                  PolyglotFileIcon(filePath: widget.displayPath, size: 13.5),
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
                    _DiffModeToggle(
                      splitView: _splitView,
                      onChanged: (v) => setState(() => _splitView = v),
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
                      icon: _copied ? PolyglotIcons.check : PolyglotIcons.copy,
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
                style: PolyglotTypography.mono(colors.textMuted, size: 11.5),
              ),
            )
          else if (widget.expandViewport && controller != null)
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Automatically keep Unified when narrow (<540px) even if
                  // Split was toggled, so ribbons and panes stay legible.
                  final useSplit = _splitView && constraints.maxWidth >= 520;
                  return useSplit
                      ? SideBySideDiff(
                          controller: controller,
                          theme: theme,
                          inlayBuilder: (_, _) => const SizedBox.shrink(),
                        )
                      : UnifiedDiff(
                          controller: controller,
                          theme: theme,
                          inlayBuilder: (_, _) => const SizedBox.shrink(),
                        );
                },
              ),
            )
          else if (controller != null)
            _CompactInlineDiffBody(
              controller: controller,
              theme: theme,
              diff: _computedDiff,
              maxLines: widget.maxLines,
              onViewFullDiff: widget.onViewFullDiff,
            ),
        ],
      ),
    );
  }
}

/// Bounded-height inline diff snippet used inside ApprovalBar & ToolCallRow,
/// powered by the same `diff_view 0.4.0` `UnifiedDiff` engine.
final class _CompactInlineDiffBody extends StatelessWidget {
  const _CompactInlineDiffBody({
    required this.controller,
    required this.theme,
    required this.diff,
    this.maxLines,
    this.onViewFullDiff,
  });

  final DiffViewController controller;
  final DiffThemeData theme;
  final TextDiff diff;
  final int? maxLines;
  final VoidCallback? onViewFullDiff;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final totalRows = math.max(
      1,
      diff.document.blocks.fold<int>(
        0,
        (sum, b) =>
            sum + (b.old.end - b.old.start) + (b.neu.end - b.neu.start) + 3,
      ),
    );
    final limit = maxLines ?? 14;
    final visibleRows = math.min(totalRows, limit);
    final truncated = maxLines != null && totalRows > maxLines!;
    final rowHeight = theme.fontSize * theme.lineHeightFactor;
    final height = (visibleRows * rowHeight + 12).clamp(64.0, 280.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: UnifiedDiff(
            controller: controller,
            theme: theme,
            inlayBuilder: (_, _) => const SizedBox.shrink(),
          ),
        ),
        if (truncated)
          Container(
            color: colors.bgSubtle,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              children: [
                Text(
                  '… ${totalRows - visibleRows} more lines',
                  style: PolyglotTypography.monoBadge(
                    colors.textMuted,
                    size: 10.5,
                    weight: FontWeight.w400,
                  ),
                ),
                const Spacer(),
                if (onViewFullDiff != null)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: onViewFullDiff,
                      child: Text(
                        'View full diff →',
                        style: PolyglotTypography.uiLabel(
                          colors.accentPrimary,
                          size: 11,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

final class _DiffModeToggle extends StatelessWidget {
  const _DiffModeToggle({required this.splitView, required this.onChanged});

  final bool splitView;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
            selected: !splitView,
            onTap: () => onChanged(false),
          ),
          _SegOption(
            label: 'Split',
            selected: splitView,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

final class _SegOption extends StatelessWidget {
  const _SegOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? colors.bgAccentSubtle : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: PolyglotTypography.uiLabel(
              selected ? colors.accentPrimary : colors.textMuted,
              size: 10.5,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
