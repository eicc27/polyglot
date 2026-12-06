import 'dart:io';

import 'package:acp/acp.dart';
import 'package:material_ui/material_ui.dart';

import '../../../agents/agent_profile.dart';
import '../../../agents/composer_attachment.dart';
import '../../../services/workspace_file_indexer.dart';
import '../../../session/slash_command_catalog.dart';
import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/provider_icon.dart';

/// Uniform 28px single-line attachment strip with automatic `+N more ⌄`
/// overflow collapse so large batches of files/images never distort the composer.
final class ComposerAttachmentStrip extends StatelessWidget {
  const ComposerAttachmentStrip({
    super.key,
    required this.attachments,
    required this.onRemove,
    this.onTapAttachment,
    this.maxVisible = 3,
  });

  final List<ComposerAttachment> attachments;
  final ValueChanged<String> onRemove;
  final ValueChanged<ComposerAttachment>? onTapAttachment;
  final int maxVisible;

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) return const SizedBox.shrink();
    final visible = attachments.take(maxVisible).toList(growable: false);
    final overflowCount = attachments.length - visible.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 28,
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < visible.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      _UniformAttachmentChip(
                        attachment: visible[i],
                        onTap: onTapAttachment != null
                            ? () => onTapAttachment!(visible[i])
                            : null,
                        onRemove: () => onRemove(visible[i].id),
                      ),
                    ],
                    if (overflowCount > 0) ...[
                      const SizedBox(width: 6),
                      _OverflowAttachmentsPill(
                        count: overflowCount,
                        allAttachments: attachments,
                        onRemove: onRemove,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _UniformAttachmentChip extends StatefulWidget {
  const _UniformAttachmentChip({
    required this.attachment,
    required this.onRemove,
    this.onTap,
  });

  final ComposerAttachment attachment;
  final VoidCallback onRemove;
  final VoidCallback? onTap;

  @override
  State<_UniformAttachmentChip> createState() => _UniformAttachmentChipState();
}

final class _UniformAttachmentChipState extends State<_UniformAttachmentChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final att = widget.attachment;
    final sizeLabel = att.kind == ComposerAttachmentKind.image
        ? att.formattedSize
        : null;

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
        height: 28,
        padding: const EdgeInsets.fromLTRB(6, 0, 7, 0),
        decoration: BoxDecoration(
          color: _hovered
              ? colors.bgHover
              : (context.isDark ? colors.bgCanvas : colors.bgSubtle),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildLeading(colors, att),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 165),
              child: Text(
                att.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PolyglotTypography.uiLabel(
                  colors.textPrimary,
                  size: 11.5,
                  weight: FontWeight.w500,
                ),
              ),
            ),
            if (sizeLabel != null) ...[
              const SizedBox(width: 5),
              Text(
                sizeLabel,
                style: PolyglotTypography.mono(colors.textMuted, size: 10),
              ),
            ],
            const SizedBox(width: 5),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    PolyglotIcons.close,
                    size: 12,
                    color: _hovered ? colors.textPrimary : colors.textMuted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildLeading(PolyglotColors colors, ComposerAttachment att) {
    switch (att.kind) {
      case ComposerAttachmentKind.image:
        final bytes = att.bytes;
        final filePath = att.path;
        Widget fallback() => Container(
          color: colors.bgHover,
          child: Icon(
            Icons.image_outlined,
            size: 12,
            color: colors.textMuted,
          ),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            width: 18,
            height: 18,
            child: bytes != null && bytes.isNotEmpty
                ? Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback(),
                  )
                : (filePath != null && File(filePath).existsSync()
                      ? Image.file(
                          File(filePath),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => fallback(),
                        )
                      : fallback()),
          ),
        );
      case ComposerAttachmentKind.folder:
        return const PolyglotFolderIcon(size: 14);
      case ComposerAttachmentKind.file:
        return PolyglotFileIcon(
          filePath: att.path ?? att.displayName,
          size: 14,
        );
    }
  }
}

final class _OverflowAttachmentsPill extends StatefulWidget {
  const _OverflowAttachmentsPill({
    required this.count,
    required this.allAttachments,
    required this.onRemove,
  });

  final int count;
  final List<ComposerAttachment> allAttachments;
  final ValueChanged<String> onRemove;

  @override
  State<_OverflowAttachmentsPill> createState() =>
      _OverflowAttachmentsPillState();
}

final class _OverflowAttachmentsPillState
    extends State<_OverflowAttachmentsPill> {
  final GlobalKey _key = GlobalKey();
  bool _hovered = false;

  Future<void> _showOverflowPopover() async {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    final screen = overlay.size;
    const width = 280.0;
    final left = rect.left.clamp(
      12.0,
      (screen.width - width - 12.0).clamp(12.0, double.infinity),
    );

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss attachments',
      barrierColor: Colors.transparent,
      transitionDuration: PolyglotMotion.fast(context),
      pageBuilder: (dialogContext, _, _) {
        final colors = dialogContext.colors;
        final isDark = dialogContext.isDark;
        return Stack(
          children: [
            Positioned(
              left: left,
              bottom: screen.height - rect.top + 8,
              child: Material(
                color: Colors.transparent,
                child: StatefulBuilder(
                  builder: (ctx, setModalState) => Container(
                    width: width,
                    constraints: const BoxConstraints(maxHeight: 260),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: colors.bgElevated,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: colors.borderSubtle.withValues(alpha: 0.65),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.45 : 0.14,
                          ),
                          offset: const Offset(0, -8),
                          blurRadius: 24,
                          spreadRadius: -4,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 3, 12, 5),
                          child: Text(
                            'ATTACHMENTS (${widget.allAttachments.length})',
                            style: PolyglotTypography.mono(
                              colors.textMuted,
                              size: 10,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Flexible(
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final att in widget.allAttachments)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    child: Row(
                                      children: [
                                        if (att.kind ==
                                            ComposerAttachmentKind.folder)
                                          const PolyglotFolderIcon(size: 14)
                                        else if (att.kind ==
                                            ComposerAttachmentKind.file)
                                          PolyglotFileIcon(
                                            filePath:
                                                att.path ?? att.displayName,
                                            size: 14,
                                          )
                                        else
                                          Icon(
                                            Icons.image_outlined,
                                            size: 14,
                                            color: colors.textMuted,
                                          ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            att.relativePath ?? att.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: PolyglotTypography.uiLabel(
                                              colors.textPrimary,
                                              size: 11.5,
                                            ),
                                          ),
                                        ),
                                        MouseRegion(
                                          cursor: SystemMouseCursors.click,
                                          child: GestureDetector(
                                            onTap: () {
                                              widget.onRemove(att.id);
                                              Navigator.of(dialogContext).pop();
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: Icon(
                                                PolyglotIcons.close,
                                                size: 12.5,
                                                color: colors.textMuted,
                                              ),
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        key: _key,
        behavior: HitTestBehavior.opaque,
        onTap: _showOverflowPopover,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _hovered
                ? colors.bgHover
                : colors.bgHover.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '+${widget.count} more',
                style: PolyglotTypography.uiLabel(
                  colors.textSecondary,
                  size: 11.5,
                  weight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                PolyglotIcons.chevronDown,
                size: 13.5,
                color: colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Grouped, fuzzy-ranked floating `/` slash-command popover matching Figma `05B`:
/// - `BUILT-IN WORKFLOWS`
/// - `POLYGLOT UNIVERSAL COMMANDS`
/// - `SKILLS HUB · CROSS-PROVIDER`
/// with category badges, keyboard navigation skipping headers, and bottom hint bar.
final class SlashCommandPopover extends StatefulWidget {
  const SlashCommandPopover({
    super.key,
    required this.catalog,
    required this.selectedIndex,
    required this.providerKind,
    required this.providerName,
    required this.onSelect,
  });

  final SlashCommandCatalogResult catalog;
  final int selectedIndex;
  final AgentProviderKind providerKind;
  final String providerName;
  final ValueChanged<SlashCommandEntry> onSelect;

  @override
  State<SlashCommandPopover> createState() => _SlashCommandPopoverState();
}

final class _SlashCommandPopoverState extends State<SlashCommandPopover> {
  static const double _rowHeight = 33;
  static const double _headerHeight = 24;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureSelectedVisible());
  }

  @override
  void didUpdateWidget(covariant SlashCommandPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    final listChanged =
        widget.catalog.entries.length != oldWidget.catalog.entries.length;
    if (listChanged) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureSelectedVisible(),
      );
    } else if (widget.selectedIndex != oldWidget.selectedIndex) {
      _ensureSelectedVisible();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  double _offsetForSelectableIndex(int idx) {
    if (idx <= 0) return 0.0;
    var y = 0.0;
    for (final group in widget.catalog.sections) {
      y += _headerHeight;
      final end = group.startIndex + group.entries.length;
      if (idx < end) {
        return y + (idx - group.startIndex) * _rowHeight;
      }
      y += group.entries.length * _rowHeight;
    }
    return y;
  }

  void _ensureSelectedVisible() {
    if (!mounted || widget.catalog.isEmpty) return;
    void jump() {
      if (!mounted || !_scrollController.hasClients) return;
      final clamped = widget.selectedIndex.clamp(
        0,
        widget.catalog.entries.length - 1,
      );
      final rowTop = _offsetForSelectableIndex(clamped);
      final rowBottom = rowTop + _rowHeight;
      final pos = _scrollController.position;
      if (rowTop < pos.pixels) {
        _scrollController.jumpTo(rowTop.clamp(0.0, pos.maxScrollExtent));
      } else if (rowBottom > pos.pixels + pos.viewportDimension) {
        final target = (rowBottom - pos.viewportDimension).clamp(
          0.0,
          pos.maxScrollExtent,
        );
        _scrollController.jumpTo(target);
      }
    }

    if (!_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) => jump());
    } else {
      jump();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.catalog.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    final isDark = context.isDark;
    final clampedIdx = widget.selectedIndex.clamp(
      0,
      widget.catalog.entries.length - 1,
    );
    final selectedEntry = widget.catalog.entries[clampedIdx];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      constraints: const BoxConstraints(maxHeight: 420, maxWidth: 560),
      decoration: BoxDecoration(
        color: colors.bgElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: colors.borderSubtle.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
            offset: const Offset(0, -6),
            blurRadius: 22,
            spreadRadius: -4,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header bar
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                ProviderIcon(
                  kind: widget.providerKind,
                  size: 12,
                  color: colors.textMuted,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'SLASH COMMANDS · ${widget.providerName.toUpperCase()} + POLYGLOT',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.mono(
                      colors.textMuted,
                      size: 10,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '↑↓ · Tab/Enter · Esc',
                  style: PolyglotTypography.mono(
                    colors.textMuted.withValues(alpha: 0.8),
                    size: 10,
                  ),
                ),
              ],
            ),
          ),
          // Grouped command rows
          Flexible(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
              shrinkWrap: true,
              children: [
                for (final group in widget.catalog.sections) ...[
                  SizedBox(
                    height: _headerHeight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.section.headerLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PolyglotTypography.mono(
                                colors.textMuted,
                                size: 9.5,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${group.entries.length}',
                            style: PolyglotTypography.mono(
                              colors.textMuted.withValues(alpha: 0.75),
                              size: 9.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (var i = 0; i < group.entries.length; i++)
                    _buildCommandRow(
                      colors,
                      entry: group.entries[i],
                      active: group.startIndex + i == clampedIdx,
                    ),
                ],
              ],
            ),
          ),
          // Bottom hint footer (matches Figma 05B)
          Divider(
            height: 1,
            thickness: 1,
            color: colors.borderSubtle.withValues(alpha: 0.5),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
            color: colors.bgSubtle.withValues(alpha: 0.55),
            child: Text(
              '↵ ${selectedEntry.footerHint}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PolyglotTypography.uiLabel(
                colors.textSecondary,
                size: 11,
                weight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommandRow(
    PolyglotColors colors, {
    required SlashCommandEntry entry,
    required bool active,
  }) {
    final badge = entry.badgeLabel;
    final (Color badgeBg, Color badgeFg) = switch (entry.origin) {
      SlashCommandOrigin.polyglotUniversal => (
        colors.bgAccentSubtle,
        colors.accentPrimary,
      ),
      SlashCommandOrigin.skillCompat => (
        colors.bgSubtle,
        colors.accentSecondary,
      ),
      SlashCommandOrigin.skillNative => (
        colors.statusOkSubtle,
        colors.statusOk,
      ),
      SlashCommandOrigin.providerNative => (
        colors.bgSubtle,
        colors.textMuted,
      ),
    };

    return SizedBox(
      height: _rowHeight,
      child: _TonalPopoverRow(
        selected: active,
        selectedColor: colors.bgAccentSubtle,
        onTap: () => widget.onSelect(entry),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 500.0;
            final compact = maxW < 340;
            final maxNameW = (maxW * (compact ? 0.44 : 0.36)).clamp(64.0, 185.0);
            final maxHintW = (maxW * (compact ? 0.28 : 0.26)).clamp(48.0, 145.0);
            return Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxNameW),
                  child: Text(
                    '/${entry.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.mono(
                      active ? colors.accentPrimary : colors.textPrimary,
                      size: 11.5,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                if (entry.argHint != null) ...[
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxHintW),
                    child: _SlashArgHintPill(
                      text: entry.argHint!,
                      colors: colors,
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.uiLabel(
                      active ? colors.textPrimary : colors.textSecondary,
                      size: 11.5,
                      weight: FontWeight.w400,
                    ),
                  ),
                ),
                if (badge != null && !compact) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge,
                      style: PolyglotTypography.mono(
                        badgeFg,
                        size: 9.5,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Non-blocking inline suggestion banner shown when a user types a
/// provider-specific command not supported on the active provider (Figma `06A`).
final class UnsupportedCommandBanner extends StatelessWidget {
  const UnsupportedCommandBanner({
    super.key,
    required this.notice,
    required this.onSwitchProvider,
  });

  final UnsupportedCommandNotice notice;
  final VoidCallback onSwitchProvider;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: colors.bgElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle.withValues(alpha: 0.75)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              notice.message,
              style: PolyglotTypography.uiLabel(
                colors.textPrimary,
                size: 12,
                weight: FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 10),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onSwitchProvider,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.bgAccentSubtle,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProviderIcon(
                      kind: AgentProviderKind.antigravity,
                      size: 12,
                      color: colors.accentPrimary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Switch to ${notice.suggestedProviderName} →',
                      style: PolyglotTypography.uiLabel(
                        colors.accentPrimary,
                        size: 11.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Calm live status & Pause/Resume/Clear strip shown above the docked composer
/// whenever an autonomous `/goal` run is active, paused, blocked, or complete.
final class ActiveGoalControlStrip extends StatelessWidget {
  const ActiveGoalControlStrip({
    super.key,
    required this.goal,
    required this.onAction,
  });

  final GoalSnapshot goal;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    if (goal.status == GoalStatus.idle) return const SizedBox.shrink();
    final colors = context.colors;
    final (String statusLabel, Color statusColor) = switch (goal.status) {
      GoalStatus.active => ('Goal active', colors.accentPrimary),
      GoalStatus.paused => ('Goal paused', colors.accentSecondary),
      GoalStatus.blocked => ('Goal blocked', colors.accentSecondary),
      GoalStatus.complete => ('Goal complete', colors.statusOk),
      GoalStatus.limited => ('Goal stopped', colors.statusDanger),
      GoalStatus.idle => ('Goal', colors.textMuted),
    };

    final progress = goal.tokenProgress;
    final budgetText =
        goal.tokensUsed != null && goal.tokenBudget != null && goal.tokenBudget! > 0
        ? '${_compactTokens(goal.tokensUsed!)} / ${_compactTokens(goal.tokenBudget!)}'
        : (goal.timeUsedSeconds != null ? '${goal.timeUsedSeconds}s' : null);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(11, 6, 8, 6),
      decoration: BoxDecoration(
        color: colors.bgElevated,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: colors.borderSubtle.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            statusLabel,
            style: PolyglotTypography.uiLabel(
              statusColor,
              size: 11,
              weight: FontWeight.w600,
            ),
          ),
          if (goal.objective != null && goal.objective!.trim().isNotEmpty) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                goal.objective!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PolyglotTypography.uiLabel(
                  colors.textSecondary,
                  size: 11.5,
                  weight: FontWeight.w400,
                ),
              ),
            ),
          ] else
            const Spacer(),
          if (progress != null) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 56,
              height: 4,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: progress,
                  backgroundColor: colors.bgHover,
                  valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                ),
              ),
            ),
          ],
          if (budgetText != null) ...[
            const SizedBox(width: 6),
            Text(
              budgetText,
              style: PolyglotTypography.mono(colors.textMuted, size: 10),
            ),
          ],
          const SizedBox(width: 8),
          if (goal.status == GoalStatus.active)
            _GoalMiniAction(label: 'Pause', onTap: () => onAction('pause'))
          else if (goal.status == GoalStatus.paused ||
              goal.status == GoalStatus.blocked)
            _GoalMiniAction(
              label: 'Resume',
              accent: true,
              onTap: () => onAction('resume'),
            ),
          const SizedBox(width: 4),
          _GoalMiniAction(label: 'Clear', onTap: () => onAction('clear')),
        ],
      ),
    );
  }

  static String _compactTokens(int count) {
    if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}k';
    return '$count';
  }
}

final class _GoalMiniAction extends StatelessWidget {
  const _GoalMiniAction({
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: accent ? colors.bgAccentSubtle : colors.bgSubtle,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            label,
            style: PolyglotTypography.uiLabel(
              accent ? colors.accentPrimary : colors.textSecondary,
              size: 10.5,
              weight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Border-diet floating `@` workspace file & folder context picker using real
/// bundled MIT Catppuccin SVGs (`mocha` / `latte`).
final class WorkspaceMentionPopover extends StatefulWidget {
  const WorkspaceMentionPopover({
    super.key,
    required this.query,
    required this.items,
    required this.selectedIndex,
    required this.isLoading,
    required this.onSelect,
  });

  final String query;
  final List<WorkspaceContextItem> items;
  final int selectedIndex;
  final bool isLoading;
  final ValueChanged<WorkspaceContextItem> onSelect;

  @override
  State<WorkspaceMentionPopover> createState() =>
      _WorkspaceMentionPopoverState();
}

final class _WorkspaceMentionPopoverState
    extends State<WorkspaceMentionPopover> {
  static const double _rowHeight = 34;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureSelectedVisible());
  }

  @override
  void didUpdateWidget(covariant WorkspaceMentionPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    final listChanged =
        widget.items.length != oldWidget.items.length ||
        widget.query != oldWidget.query;
    if (listChanged) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureSelectedVisible(),
      );
    } else if (widget.selectedIndex != oldWidget.selectedIndex) {
      _ensureSelectedVisible();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _ensureSelectedVisible() {
    if (!mounted || widget.items.isEmpty) return;
    if (!_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollIndexIntoView(
            _scrollController,
            widget.selectedIndex.clamp(0, widget.items.length - 1),
            _rowHeight,
          );
        }
      });
      return;
    }
    _scrollIndexIntoView(
      _scrollController,
      widget.selectedIndex.clamp(0, widget.items.length - 1),
      _rowHeight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      constraints: const BoxConstraints(maxHeight: 248, maxWidth: 540),
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
      decoration: BoxDecoration(
        color: colors.bgElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: colors.borderSubtle.withValues(alpha: 0.65)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
            offset: const Offset(0, -6),
            blurRadius: 22,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.query.isEmpty
                        ? 'ADD WORKSPACE CONTEXT'
                        : 'ADD WORKSPACE CONTEXT · @${widget.query}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.mono(
                      colors.textMuted,
                      size: 10,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  widget.isLoading
                      ? 'Scanning…'
                      : '${widget.items.length} ${widget.items.length == 1 ? 'match' : 'matches'}',
                  style: PolyglotTypography.mono(
                    colors.textMuted.withValues(alpha: 0.8),
                    size: 10,
                  ),
                ),
              ],
            ),
          ),
          if (widget.items.isEmpty && !widget.isLoading)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Text(
                'No matching workspace files or folders.',
                style: PolyglotTypography.uiLabel(
                  colors.textMuted,
                  size: 11.5,
                  weight: FontWeight.w400,
                ),
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                controller: _scrollController,
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemExtent: _rowHeight,
                itemCount: widget.items.length,
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  final active = index == widget.selectedIndex;
                  return _TonalPopoverRow(
                    selected: active,
                    onTap: () => widget.onSelect(item),
                    child: Row(
                      children: [
                        if (item.isDirectory)
                          const PolyglotFolderIcon(size: 15)
                        else
                          PolyglotFileIcon(
                            filePath: item.absolutePath,
                            size: 15,
                          ),
                        const SizedBox(width: 9),
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PolyglotTypography.uiLabel(
                            colors.textPrimary,
                            size: 12,
                            weight: active ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                        if (item.parentDir.isNotEmpty) ...[
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              item.parentDir,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PolyglotTypography.mono(
                                colors.textMuted,
                                size: 10.5,
                              ),
                            ),
                          ),
                        ] else
                          const Spacer(),
                        if (item.isDirectory)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.bgSubtle,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Folder',
                              style: PolyglotTypography.mono(
                                colors.textSecondary,
                                size: 9.5,
                              ),
                            ),
                          )
                        else if (item.metaLabel.isNotEmpty)
                          Text(
                            item.metaLabel,
                            style: PolyglotTypography.mono(
                              colors.textMuted,
                              size: 10,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

void _scrollIndexIntoView(
  ScrollController controller,
  int index,
  double rowHeight,
) {
  if (!controller.hasClients) return;
  final pos = controller.position;
  final rowTop = index * rowHeight;
  final rowBottom = rowTop + rowHeight;
  if (rowTop < pos.pixels) {
    controller.jumpTo(rowTop.clamp(0.0, pos.maxScrollExtent));
  } else if (rowBottom > pos.pixels + pos.viewportDimension) {
    final target = (rowBottom - pos.viewportDimension).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    controller.jumpTo(target);
  }
}

final class _SlashArgHintPill extends StatelessWidget {
  const _SlashArgHintPill({required this.text, required this.colors});

  final String text;
  final PolyglotColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: PolyglotTypography.mono(colors.textMuted, size: 9.5),
      ),
    );
  }
}

final class _TonalPopoverRow extends StatefulWidget {
  const _TonalPopoverRow({
    required this.child,
    required this.onTap,
    this.selected = false,
    this.selectedColor,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool selected;
  final Color? selectedColor;

  @override
  State<_TonalPopoverRow> createState() => _TonalPopoverRowState();
}

final class _TonalPopoverRowState extends State<_TonalPopoverRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: widget.selected
                ? (widget.selectedColor ?? colors.bgHover)
                : (_hovered ? colors.bgHover : Colors.transparent),
            borderRadius: BorderRadius.circular(7),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
