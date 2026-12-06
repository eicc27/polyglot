import 'dart:convert';

import 'package:acp/acp.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../infra/desktop_window.dart';
import '../../../session/transcript_models.dart';
import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import '../review/diff_view.dart';
import 'ansi_text.dart';

/// Collapsible one-line tool summary row that expands into a calm, border-diet
/// thread-rail view (unified terminal surface, borderless inline diffs with
/// Catppuccin file icons, and zero redundant boilerplate output on file edits).
final class ToolCallRow extends StatefulWidget {
  const ToolCallRow({
    super.key,
    required this.entry,
    required this.workspacePath,
    this.onOpenDiffInReview,
    this.onPreviewFile,
  });

  final ToolCallEntry entry;
  final String workspacePath;
  final ValueChanged<String>? onOpenDiffInReview;
  final ValueChanged<String>? onPreviewFile;

  @override
  State<ToolCallRow> createState() => _ToolCallRowState();
}

final class _ToolCallRowState extends State<ToolCallRow> {
  bool _expanded = false;
  bool _copiedOutput = false;

  bool get _hasExpandableDetails =>
      widget.entry.diffs.isNotEmpty ||
      widget.entry.locations.isNotEmpty ||
      widget.entry.commandPreview != null ||
      widget.entry.outputText != null ||
      widget.entry.rawInput != null;

  Future<void> _copyOutput(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copiedOutput = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copiedOutput = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final entry = widget.entry;
    final statusColor = switch (entry.status) {
      ToolCallStatus.completed => colors.statusOk,
      ToolCallStatus.failed => colors.statusDanger,
      ToolCallStatus.pending ||
      ToolCallStatus.inProgress => colors.accentPrimary,
    };
    final kindTag = _kindLabel(entry);
    final (added, removed) = entry.diffDelta;
    final expandable = _hasExpandableDetails;
    final primaryFilePath = entry.diffs.isNotEmpty
        ? entry.diffs.first.path
        : (entry.locations.isNotEmpty ? entry.locations.first.path : null);
    final headerTitle =
        (entry.isEditKind && entry.diffs.length == 1)
            ? displayRelativePath(entry.diffs.first.path, widget.workspacePath)
            : entry.title;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MouseRegion(
          cursor: expandable
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: expandable
                ? () => setState(() => _expanded = !_expanded)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.5),
              child: Row(
                children: [
                  SizedBox(
                    width: 12,
                    child: Center(
                      child: StatusDot(
                        color: statusColor,
                        size: 6,
                        pulsing:
                            entry.status == ToolCallStatus.inProgress ||
                            entry.status == ToolCallStatus.pending,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  if (kindTag != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: entry.isEditKind
                            ? colors.accentSecondary.withValues(
                                alpha: isDark ? 0.14 : 0.13,
                              )
                            : colors.bgSubtle,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        kindTag,
                        style: PolyglotTypography.monoBadge(
                          entry.isEditKind
                              ? colors.accentSecondary
                              : colors.textMuted,
                          size: 9.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                  ],
                  if (primaryFilePath != null && entry.isEditKind) ...[
                    PolyglotFileIcon(filePath: primaryFilePath, size: 13.5),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PolyglotTypography.mono(
                        entry.status == ToolCallStatus.failed
                            ? colors.statusDanger
                            : colors.textSecondary,
                        size: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (added > 0 || removed > 0) ...[
                    const SizedBox(width: 8),
                    if (added > 0)
                      Text(
                        '+$added',
                        style: PolyglotTypography.monoBadge(
                          colors.statusOk,
                          size: 10.5,
                        ),
                      ),
                    if (added > 0 && removed > 0) const SizedBox(width: 4),
                    if (removed > 0)
                      Text(
                        '-$removed',
                        style: PolyglotTypography.monoBadge(
                          colors.statusDanger,
                          size: 10.5,
                        ),
                      ),
                  ],
                  if (primaryFilePath != null &&
                      widget.onPreviewFile != null) ...[
                    const SizedBox(width: 8),
                    PolyglotChip(
                      onTap: () => widget.onPreviewFile!(primaryFilePath),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      borderRadius: 5,
                      backgroundColor: colors.bgAccentSubtle,
                      child: Text(
                        'Preview',
                        style: PolyglotTypography.uiLabel(
                          colors.accentPrimary,
                          size: 10.5,
                        ),
                      ),
                    ),
                  ],
                  if (_expanded &&
                      entry.diffs.isNotEmpty &&
                      widget.onOpenDiffInReview != null) ...[
                    const SizedBox(width: 8),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => widget.onOpenDiffInReview!(
                          entry.toolCallId,
                        ),
                        child: Text(
                          'Review ↗',
                          style: PolyglotTypography.uiLabel(
                            colors.accentPrimary,
                            size: 11,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (expandable) ...[
                    const SizedBox(width: 5),
                    AnimatedRotation(
                      turns: _expanded ? 0.25 : 0.0,
                      duration: PolyglotMotion.fast(context),
                      curve: PolyglotMotion.easeOut,
                      child: Icon(
                        PolyglotIcons.chevronRight,
                        size: 14,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (expandable)
          AnimatedSize(
            duration: PolyglotMotion.normal(context),
            curve: PolyglotMotion.easeOut,
            alignment: Alignment.topLeft,
            child: _expanded
                ? Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 6, left: 5.25),
                    padding: const EdgeInsets.only(left: 14, top: 2, bottom: 4),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: colors.borderStrong.withValues(alpha: 0.55),
                          width: 1.5,
                        ),
                      ),
                    ),
                    child: _buildExpandedBody(context, colors, entry),
                  )
                : const SizedBox(width: double.infinity),
          ),
      ],
    );
  }

  Widget _buildExpandedBody(
    BuildContext context,
    PolyglotColors colors,
    ToolCallEntry entry,
  ) {
    final blocks = <Widget>[];
    final command = entry.commandPreview;
    final output = entry.outputText;
    final hasOutput = output != null && output.trim().isNotEmpty;

    // 1. File locations not already displayed in a diff
    if (entry.locations.isNotEmpty) {
      final diffPathsLower = <String>{
        for (final d in entry.diffs) normalizeAcpPath(d.path).toLowerCase(),
      };
      final uniquePaths = <String>{
        for (final loc in entry.locations)
          if (!diffPathsLower.contains(normalizeAcpPath(loc.path).toLowerCase()))
            normalizeAcpPath(loc.path),
      };
      if (uniquePaths.isNotEmpty) {
        blocks.add(
          LayoutBuilder(
            builder: (context, constraints) {
              final maxChipTextWidth = constraints.maxWidth.isFinite
                  ? (constraints.maxWidth - 56).clamp(80.0, 360.0)
                  : 360.0;
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final path in uniquePaths)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () {
                          if (widget.onPreviewFile != null) {
                            widget.onPreviewFile!(path);
                          } else {
                            DesktopWindow.openInDefaultApp(
                              path,
                              workspacePath: widget.workspacePath,
                            );
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.bgSubtle,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PolyglotFileIcon(filePath: path, size: 12.5),
                              const SizedBox(width: 6),
                              Flexible(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: maxChipTextWidth,
                                  ),
                                  child: Text(
                                    displayRelativePath(
                                      path,
                                      widget.workspacePath,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PolyglotTypography.monoBadge(
                                      colors.textSecondary,
                                      size: 10.5,
                                      weight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                PolyglotIcons.openInNew,
                                size: 11,
                                color: colors.textMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      }
    }

    // 2. Unified borderless terminal surface (command + ANSI output together!)
    if (command != null) {
      blocks.add(
        Container(
          decoration: BoxDecoration(
            color: colors.bgSubtle,
            borderRadius: BorderRadius.circular(9),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(
                        PolyglotIcons.terminal,
                        size: 13,
                        color: colors.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SelectableText(
                        '\$ $command',
                        style: PolyglotTypography.mono(
                          colors.textPrimary,
                          size: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                    if (hasOutput)
                      PolyglotIconButton(
                        icon: _copiedOutput
                            ? PolyglotIcons.check
                            : PolyglotIcons.copy,
                        tooltip: _copiedOutput ? 'Copied' : 'Copy output',
                        size: 12,
                        padding: const EdgeInsets.all(4),
                        color: _copiedOutput ? colors.statusOk : null,
                        onPressed: () => _copyOutput(output),
                      ),
                  ],
                ),
              ),
              if (hasOutput) ...[
                Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.borderSubtle.withValues(alpha: 0.35),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                    child: AnsiText(data: output, fontSize: 11.5),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // 3. Quiet borderless inline diffs (multi-file edits keep file headers)
    final multiDiff = entry.diffs.length > 1;
    for (final diff in entry.diffs) {
      blocks.add(
        PolyglotDiffView(
          displayPath: displayRelativePath(diff.path, widget.workspacePath),
          oldText: diff.oldText,
          newText: diff.newText,
          maxLines: 12,
          showHeader: multiDiff,
          borderless: true,
          backgroundColor: colors.bgSubtle,
          onViewFullDiff: widget.onOpenDiffInReview != null
              ? () => widget.onOpenDiffInReview!(entry.toolCallId)
              : null,
        ),
      );
    }

    // 4. Standalone output ONLY when not already shown inside the unified
    //    terminal surface AND NOT redundant boilerplate on a successful file edit.
    final suppressRedundantEditOutput =
        entry.diffs.isNotEmpty && entry.status != ToolCallStatus.failed;
    if (command == null && hasOutput && !suppressRedundantEditOutput) {
      blocks.add(
        Container(
          decoration: BoxDecoration(
            color: colors.bgSubtle,
            borderRadius: BorderRadius.circular(9),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
                child: Row(
                  children: [
                    Text(
                      entry.status == ToolCallStatus.failed
                          ? 'ERROR OUTPUT'
                          : 'OUTPUT',
                      style: PolyglotTypography.monoBadge(
                        entry.status == ToolCallStatus.failed
                            ? colors.statusDanger
                            : colors.textMuted,
                        size: 9.5,
                      ),
                    ),
                    const Spacer(),
                    PolyglotIconButton(
                      icon: _copiedOutput
                          ? PolyglotIcons.check
                          : PolyglotIcons.copy,
                      tooltip: _copiedOutput ? 'Copied' : 'Copy output',
                      size: 12,
                      padding: const EdgeInsets.all(3),
                      color: _copiedOutput ? colors.statusOk : null,
                      onPressed: () => _copyOutput(output),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: 1,
                color: colors.borderSubtle.withValues(alpha: 0.35),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(10),
                  child: AnsiText(data: output, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 5. Structured input fallback when no richer block exists yet
    if (blocks.isEmpty && entry.rawInput != null) {
      final formatted = _formatRawInput(entry.rawInput!);
      blocks.add(
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.bgSubtle,
            borderRadius: BorderRadius.circular(9),
          ),
          child: SelectableText(
            formatted,
            style: PolyglotTypography.mono(
              colors.textSecondary,
              size: 11,
              height: 1.4,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          blocks[i],
        ],
      ],
    );
  }

  static String? _kindLabel(ToolCallEntry entry) => switch (entry.kind) {
    'read' => 'READ',
    'edit' => 'EDIT',
    'delete' => 'DELETE',
    'execute' => 'RUN',
    'search' => 'SEARCH',
    'fetch' => 'FETCH',
    'think' => 'THINK',
    final other? when other.isNotEmpty => other.toUpperCase(),
    _ => null,
  };

  static String _formatRawInput(Object raw) {
    try {
      return const JsonEncoder.withIndent('  ').convert(raw);
    } catch (_) {
      return raw.toString();
    }
  }
}
