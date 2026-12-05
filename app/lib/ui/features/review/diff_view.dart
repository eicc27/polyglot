import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';

enum _DiffLineKind { context, removed, added }

final class _DiffLine {
  const _DiffLine({
    required this.kind,
    required this.text,
    this.oldLineNo,
    this.newLineNo,
  });

  final _DiffLineKind kind;
  final String text;
  final int? oldLineNo;
  final int? newLineNo;
}

/// Computes compact unified diff lines between [oldText] and [newText] using
/// prefix/suffix trimming + LCS for clean, readable hunks without external deps.
List<_DiffLine> _computeDiffLines(String? oldText, String newText) {
  final oldLines = (oldText == null || oldText.isEmpty)
      ? const <String>[]
      : oldText.split('\n');
  final newLines = newText.isEmpty ? const <String>[] : newText.split('\n');

  if (oldLines.isEmpty) {
    return [
      for (var i = 0; i < newLines.length; i++)
        _DiffLine(kind: _DiffLineKind.added, text: newLines[i], newLineNo: i + 1),
    ];
  }
  if (newLines.isEmpty) {
    return [
      for (var i = 0; i < oldLines.length; i++)
        _DiffLine(kind: _DiffLineKind.removed, text: oldLines[i], oldLineNo: i + 1),
    ];
  }

  // Trim matching prefix & suffix first for speed on large files.
  var prefix = 0;
  while (prefix < oldLines.length &&
      prefix < newLines.length &&
      oldLines[prefix] == newLines[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < oldLines.length - prefix &&
      suffix < newLines.length - prefix &&
      oldLines[oldLines.length - 1 - suffix] ==
          newLines[newLines.length - 1 - suffix]) {
    suffix++;
  }

  final midOld = oldLines.sublist(prefix, oldLines.length - suffix);
  final midNew = newLines.sublist(prefix, newLines.length - suffix);

  final result = <_DiffLine>[];
  // Show up to 2 leading context lines before the hunk.
  final ctxStart = (prefix - 2).clamp(0, prefix);
  for (var i = ctxStart; i < prefix; i++) {
    result.add(
      _DiffLine(
        kind: _DiffLineKind.context,
        text: oldLines[i],
        oldLineNo: i + 1,
        newLineNo: i + 1,
      ),
    );
  }

  // Use DP LCS on reasonably sized hunks; fall back to block replace if huge.
  if (midOld.length * midNew.length <= 25000) {
    final n = midOld.length;
    final m = midNew.length;
    final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        dp[i][j] = midOld[i] == midNew[j]
            ? dp[i + 1][j + 1] + 1
            : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
      }
    }
    var i = 0;
    var j = 0;
    while (i < n && j < m) {
      if (midOld[i] == midNew[j]) {
        result.add(
          _DiffLine(
            kind: _DiffLineKind.context,
            text: midOld[i],
            oldLineNo: prefix + i + 1,
            newLineNo: prefix + j + 1,
          ),
        );
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        result.add(
          _DiffLine(
            kind: _DiffLineKind.removed,
            text: midOld[i],
            oldLineNo: prefix + i + 1,
          ),
        );
        i++;
      } else {
        result.add(
          _DiffLine(
            kind: _DiffLineKind.added,
            text: midNew[j],
            newLineNo: prefix + j + 1,
          ),
        );
        j++;
      }
    }
    while (i < n) {
      result.add(
        _DiffLine(
          kind: _DiffLineKind.removed,
          text: midOld[i],
          oldLineNo: prefix + i + 1,
        ),
      );
      i++;
    }
    while (j < m) {
      result.add(
        _DiffLine(
          kind: _DiffLineKind.added,
          text: midNew[j],
          newLineNo: prefix + j + 1,
        ),
      );
      j++;
    }
  } else {
    for (var i = 0; i < midOld.length; i++) {
      result.add(
        _DiffLine(
          kind: _DiffLineKind.removed,
          text: midOld[i],
          oldLineNo: prefix + i + 1,
        ),
      );
    }
    for (var j = 0; j < midNew.length; j++) {
      result.add(
        _DiffLine(
          kind: _DiffLineKind.added,
          text: midNew[j],
          newLineNo: prefix + j + 1,
        ),
      );
    }
  }

  // Up to 2 trailing context lines after the hunk.
  final trailCount = suffix.clamp(0, 2);
  final oldTailStart = oldLines.length - suffix;
  final newTailStart = newLines.length - suffix;
  for (var k = 0; k < trailCount; k++) {
    result.add(
      _DiffLine(
        kind: _DiffLineKind.context,
        text: oldLines[oldTailStart + k],
        oldLineNo: oldTailStart + k + 1,
        newLineNo: newTailStart + k + 1,
      ),
    );
  }
  return result;
}

/// Aerospace-styled unified diff card shared by Approval Bar, Tool Rows, and
/// the full Review tab.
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
    this.backgroundColor,
    this.onViewFullDiff,
  });

  final String displayPath;
  final String? oldText;
  final String newText;
  final int? maxLines;
  final bool showHeader;
  final bool borderless;

  /// When true (default), long lines soft-wrap cleanly inside the available
  /// width with pinned line-number gutters. When false, lines stay unwrapped
  /// with a viewport-pinned horizontal scrollbar whenever content overflows.
  final bool wrapLines;

  /// When true (used in the full Review panel), fills bounded vertical height
  /// with a virtualized [ListView.builder] and pins the horizontal scrollbar to
  /// the bottom of the visible viewport instead of below the last line.
  final bool expandViewport;

  final Color? backgroundColor;
  final VoidCallback? onViewFullDiff;

  @override
  State<PolyglotDiffView> createState() => _PolyglotDiffViewState();
}

final class _PolyglotDiffViewState extends State<PolyglotDiffView> {
  final ScrollController _horizontalScrollController = ScrollController();
  final ScrollController _verticalScrollController = ScrollController();
  bool _copied = false;

  @override
  void dispose() {
    _horizontalScrollController.dispose();
    _verticalScrollController.dispose();
    super.dispose();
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
    final allLines = _computeDiffLines(widget.oldText, widget.newText);
    final truncated =
        widget.maxLines != null && allLines.length > widget.maxLines!;
    final visibleLines = truncated
        ? allLines.sublist(0, widget.maxLines!)
        : allLines;

    var added = 0;
    var removed = 0;
    for (final l in allLines) {
      if (l.kind == _DiffLineKind.added) added++;
      if (l.kind == _DiffLineKind.removed) removed++;
    }

    final addBg = colors.statusOk.withValues(alpha: isDark ? 0.14 : 0.11);
    final remBg = colors.statusDanger.withValues(alpha: isDark ? 0.15 : 0.10);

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
                  if (added > 0)
                    Text(
                      '+$added',
                      style: PolyglotTypography.monoBadge(
                        colors.statusOk,
                        size: 10.5,
                      ),
                    ),
                  if (added > 0 && removed > 0) const SizedBox(width: 5),
                  if (removed > 0)
                    Text(
                      '-$removed',
                      style: PolyglotTypography.monoBadge(
                        colors.statusDanger,
                        size: 10.5,
                      ),
                    ),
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
          if (visibleLines.isEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                'No textual line changes.',
                style: PolyglotTypography.mono(colors.textMuted, size: 11),
              ),
            )
          else if (widget.expandViewport)
            Expanded(
              child: _buildDiffBody(
                context,
                colors: colors,
                visibleLines: visibleLines,
                addBg: addBg,
                remBg: remBg,
              ),
            )
          else
            _buildDiffBody(
              context,
              colors: colors,
              visibleLines: visibleLines,
              addBg: addBg,
              remBg: remBg,
            ),
          if (truncated)
            Container(
              color: colors.bgSubtle,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                children: [
                  Text(
                    '… ${allLines.length - visibleLines.length} more lines',
                    style: PolyglotTypography.monoBadge(
                      colors.textMuted,
                      size: 10.5,
                      weight: FontWeight.w400,
                    ),
                  ),
                  const Spacer(),
                  if (widget.onViewFullDiff != null)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: widget.onViewFullDiff,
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
      ),
    );
  }

  Widget _buildDiffBody(
    BuildContext context, {
    required PolyglotColors colors,
    required List<_DiffLine> visibleLines,
    required Color addBg,
    required Color remBg,
  }) {
    final codeStyle = PolyglotTypography.mono(
      colors.textPrimary,
      size: 11.5,
      height: 1.4,
    );

    if (widget.wrapLines) {
      if (widget.expandViewport) {
        return SelectionArea(
          child: Scrollbar(
            controller: _verticalScrollController,
            thickness: 6,
            radius: const Radius.circular(3),
            child: ListView.builder(
              controller: _verticalScrollController,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: visibleLines.length,
              itemBuilder: (_, index) => _buildLineRow(
                visibleLines[index],
                colors: colors,
                codeStyle: codeStyle,
                addBg: addBg,
                remBg: remBg,
                wrap: true,
              ),
            ),
          ),
        );
      }
      return SelectionArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final line in visibleLines)
                _buildLineRow(
                  line,
                  colors: colors,
                  codeStyle: codeStyle,
                  addBg: addBg,
                  remBg: remBg,
                  wrap: true,
                ),
            ],
          ),
        ),
      );
    }

    // Unwrapped horizontal-scroll mode: measure longest line width so the
    // horizontal scrollbar stays pinned to the bottom of the visible viewport
    // (never buried off-screen below line N) and appears automatically on overflow.
    final contentWidth = _measureUnwrappedContentWidth(
      context,
      visibleLines,
      codeStyle,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : contentWidth;
        final effectiveWidth = math.max(viewportW, contentWidth);
        final hasOverflow = contentWidth > viewportW + 1;

        if (widget.expandViewport && constraints.maxHeight.isFinite) {
          return SelectionArea(
            child: Scrollbar(
              controller: _horizontalScrollController,
              thumbVisibility: hasOverflow,
              thickness: 6,
              radius: const Radius.circular(3),
              notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
              child: SingleChildScrollView(
                controller: _horizontalScrollController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: effectiveWidth,
                  height: constraints.maxHeight,
                  child: Scrollbar(
                    controller: _verticalScrollController,
                    thickness: 6,
                    radius: const Radius.circular(3),
                    child: ListView.builder(
                      controller: _verticalScrollController,
                      padding: EdgeInsets.fromLTRB(
                        0,
                        4,
                        0,
                        hasOverflow ? 12 : 4,
                      ),
                      itemCount: visibleLines.length,
                      itemBuilder: (_, index) => _buildLineRow(
                        visibleLines[index],
                        colors: colors,
                        codeStyle: codeStyle,
                        addBg: addBg,
                        remBg: remBg,
                        wrap: false,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return SelectionArea(
          child: Scrollbar(
            controller: _horizontalScrollController,
            thumbVisibility: hasOverflow,
            thickness: 5,
            radius: const Radius.circular(3),
            child: SingleChildScrollView(
              controller: _horizontalScrollController,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: effectiveWidth,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(0, 3, 0, hasOverflow ? 10 : 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final line in visibleLines)
                        _buildLineRow(
                          line,
                          colors: colors,
                          codeStyle: codeStyle,
                          addBg: addBg,
                          remBg: remBg,
                          wrap: false,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  double _measureUnwrappedContentWidth(
    BuildContext context,
    List<_DiffLine> lines,
    TextStyle style,
  ) {
    // 10 (left pad) + 28 (old) + 6 + 28 (new) + 8 + 12 (sign) + 10 (right pad) + 20 buffer
    const gutterAndPad = 122.0;
    if (lines.isEmpty) return gutterAndPad;
    final candidates = List<_DiffLine>.of(lines)
      ..sort((a, b) => b.text.length.compareTo(a.text.length));
    final count = math.min(3, candidates.length);
    final scaler = MediaQuery.textScalerOf(context);
    var maxTextW = 0.0;
    for (var i = 0; i < count; i++) {
      final painter = TextPainter(
        text: TextSpan(text: candidates[i].text, style: style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      if (painter.width > maxTextW) maxTextW = painter.width;
      painter.dispose();
    }
    return gutterAndPad + maxTextW;
  }

  Widget _buildLineRow(
    _DiffLine line, {
    required PolyglotColors colors,
    required TextStyle codeStyle,
    required Color addBg,
    required Color remBg,
    required bool wrap,
  }) {
    final textWidget = Text(
      line.text,
      softWrap: wrap,
      maxLines: wrap ? null : 1,
      overflow: wrap ? TextOverflow.visible : TextOverflow.clip,
      style: codeStyle,
    );

    return Container(
      color: switch (line.kind) {
        _DiffLineKind.added => addBg,
        _DiffLineKind.removed => remBg,
        _DiffLineKind.context => Colors.transparent,
      },
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '${line.oldLineNo ?? ''}',
              textAlign: TextAlign.right,
              style: PolyglotTypography.mono(
                colors.textMuted.withValues(alpha: 0.7),
                size: 10.5,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 28,
            child: Text(
              '${line.newLineNo ?? ''}',
              textAlign: TextAlign.right,
              style: PolyglotTypography.mono(
                colors.textMuted.withValues(alpha: 0.7),
                size: 10.5,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 12,
            child: Text(
              switch (line.kind) {
                _DiffLineKind.added => '+',
                _DiffLineKind.removed => '-',
                _DiffLineKind.context => ' ',
              },
              style: PolyglotTypography.mono(
                switch (line.kind) {
                  _DiffLineKind.added => colors.statusOk,
                  _DiffLineKind.removed => colors.statusDanger,
                  _DiffLineKind.context => colors.textMuted,
                },
                size: 11.5,
                weight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
          Expanded(child: textWidget),
        ],
      ),
    );
  }
}
