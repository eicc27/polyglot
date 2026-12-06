import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../infra/desktop_window.dart';
import '../../../services/app_settings.dart';
import '../../../session/transcript_models.dart';
import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import 'diff_view.dart';

/// Border-diet full diff viewer tab inside the right Context Panel (M2).
final class ReviewTab extends StatefulWidget {
  const ReviewTab({
    super.key,
    required this.diffs,
    required this.workspacePath,
    this.focusedToolCallId,
    this.focusRevision = 0,
    this.settings,
  });

  final List<SessionDiffEntry> diffs;
  final String? workspacePath;
  final String? focusedToolCallId;
  final int focusRevision;
  final AppSettings? settings;

  @override
  State<ReviewTab> createState() => _ReviewTabState();
}

final class _ReviewTabState extends State<ReviewTab> {
  String? _selectedDiffId;
  PolyglotDiffDisplayMode _diffMode = PolyglotDiffDisplayMode.unified;

  @override
  void didUpdateWidget(covariant ReviewTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusedToolCallId != null &&
        (widget.focusedToolCallId != oldWidget.focusedToolCallId ||
            widget.focusRevision != oldWidget.focusRevision)) {
      for (final d in widget.diffs) {
        if (d.toolCallId == widget.focusedToolCallId) {
          _selectedDiffId = d.id;
          break;
        }
      }
    }
  }

  SessionDiffEntry _resolveSelected() {
    if (_selectedDiffId != null) {
      for (final d in widget.diffs) {
        if (d.id == _selectedDiffId) return d;
      }
    }
    if (widget.focusedToolCallId != null) {
      for (final d in widget.diffs) {
        if (d.toolCallId == widget.focusedToolCallId) return d;
      }
    }
    return widget.diffs.last;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (widget.diffs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PolyglotIcons.diff, size: 22, color: colors.textMuted),
              const SizedBox(height: 10),
              Text(
                'No file diffs yet.',
                style: PolyglotTypography.uiLabel(
                  colors.textSecondary,
                  size: 12.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'File edits and approval diffs will appear here for full review.',
                textAlign: TextAlign.center,
                style: PolyglotTypography.uiLabel(
                  colors.textMuted,
                  size: 11.5,
                  weight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final current = _resolveSelected();
    final orderedDiffs = widget.diffs.reversed.toList(growable: false);
    final normalizedDisplayPath = current.displayPath.replaceAll(r'\', '/');
    final dir = p.posix.dirname(normalizedDisplayPath);
    final showDir = dir.isNotEmpty && dir != '.';

    return LayoutBuilder(
      builder: (context, constraints) {
        // PolyglotDiffView sits inside 12px horizontal padding on each side.
        final canSplit =
            (constraints.maxWidth - 24) >= kPolyglotDiffSplitMinWidth;
        final inlineToggle = constraints.maxWidth >= 420;
        final modeToggle = PolyglotDiffModeToggle(
          mode: _diffMode,
          canSplit: canSplit,
          disabledSplitTooltip: 'Widen panel for Split view',
          onChanged: (next) => setState(() => _diffMode = next),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (orderedDiffs.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < orderedDiffs.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        _DiffFilePill(
                          entry: orderedDiffs[i],
                          selected: orderedDiffs[i].id == current.id,
                          onTap: () => setState(
                            () => _selectedDiffId = orderedDiffs[i].id,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PolyglotFileIcon(filePath: current.path, size: 15),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          current.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PolyglotTypography.monoBadge(
                            colors.textPrimary,
                            size: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (current.addedLines > 0)
                        Text(
                          '+${current.addedLines}',
                          style: PolyglotTypography.monoBadge(
                            colors.statusOk,
                            size: 10.5,
                          ),
                        ),
                      if (current.addedLines > 0 && current.removedLines > 0)
                        const SizedBox(width: 4),
                      if (current.removedLines > 0)
                        Text(
                          '-${current.removedLines}',
                          style: PolyglotTypography.monoBadge(
                            colors.statusDanger,
                            size: 10.5,
                          ),
                        ),
                      if (inlineToggle) ...[
                        const SizedBox(width: 8),
                        modeToggle,
                      ],
                      const SizedBox(width: 6),
                      PolyglotIconButton(
                        icon: PolyglotIcons.folderOpen,
                        tooltip: 'Reveal in folder',
                        size: 13.5,
                        padding: const EdgeInsets.all(4),
                        onPressed: () => DesktopWindow.revealInFileManager(
                          current.path,
                          workspacePath: widget.workspacePath,
                        ),
                      ),
                      PolyglotIconButton(
                        icon: PolyglotIcons.openInNew,
                        tooltip:
                            'Open in ${widget.settings?.externalEditorLabel ?? 'editor'}',
                        size: 13.5,
                        padding: const EdgeInsets.all(4),
                        onPressed: () => DesktopWindow.openInExternalEditor(
                          current.path,
                          workspacePath: widget.workspacePath,
                          settings: widget.settings,
                        ),
                      ),
                    ],
                  ),
                  if (current.isPending || showDir || !inlineToggle) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        if (current.isPending) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.accentSecondary.withValues(
                                alpha: context.isDark ? 0.14 : 0.13,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StatusDot(
                                  color: colors.accentSecondary,
                                  size: 5,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Pending',
                                  style: PolyglotTypography.monoBadge(
                                    colors.accentSecondary,
                                    size: 9.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (showDir)
                          Expanded(
                            child: Text(
                              dir,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PolyglotTypography.monoBadge(
                                colors.textMuted,
                                size: 10.5,
                                weight: FontWeight.w400,
                              ),
                            ),
                          )
                        else if (!inlineToggle)
                          const Spacer(),
                        if (!inlineToggle) ...[
                          if (showDir) const SizedBox(width: 8),
                          modeToggle,
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                child: PolyglotDiffView(
                  displayPath: current.displayPath,
                  oldText: current.oldText,
                  newText: current.newText,
                  showHeader: false,
                  borderless: true,
                  expandViewport: true,
                  mode: _diffMode,
                  onModeChanged: (next) => setState(() => _diffMode = next),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

final class _DiffFilePill extends StatelessWidget {
  const _DiffFilePill({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final SessionDiffEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PolyglotChip(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      borderRadius: 6,
      backgroundColor: selected ? colors.bgAccentSubtle : colors.bgHover,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PolyglotFileIcon(filePath: entry.path, size: 12.5),
          const SizedBox(width: 5),
          Text(
            entry.fileName,
            style: PolyglotTypography.uiLabel(
              selected ? colors.accentPrimary : colors.textSecondary,
              size: 11,
            ),
          ),
          if (entry.addedLines > 0 || entry.removedLines > 0) ...[
            const SizedBox(width: 5),
            Text(
              '+${entry.addedLines}/-${entry.removedLines}',
              style: PolyglotTypography.monoBadge(
                colors.textMuted,
                size: 9.5,
                weight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
