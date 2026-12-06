import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../agents/agent_registry.dart';
import '../../infra/desktop_window.dart';
import '../../infra/log_buffer.dart';
import '../../services/app_settings.dart';
import '../../session/session_controller.dart';
import '../../session/transcript_models.dart';
import '../design/aerospace_icons.dart';
import '../design/polyglot_icons.dart';
import '../design/polyglot_theme.dart';
import '../design/primitives.dart';
import '../features/changes/changes_tab.dart';
import '../features/log/log_tab.dart';
import '../features/plan/plan_tab.dart';
import '../features/preview/file_preview_pane.dart';
import '../features/preview/preview_plugin.dart';
import '../features/review/review_tab.dart';
import '../features/usage/usage_widgets.dart';
import 'dart:typed_data';

/// Views hosted inside the collapsible right Context Panel.
enum ContextPanelTab { review, plan, changes, preview, usage, log }

/// Collapsible right Context Panel frame with a **progressive-exposure**
/// single-focus header: displays only the active view dropdown on the left
/// (`Review 1 ▾`, `Plan 2/4 ▾`, `Changes 3 ▾`, `Log ▾`) plus quiet icon-only
/// quick-jumps on the right strictly for other populated views.
final class ContextPanel extends StatefulWidget {
  const ContextPanel({
    super.key,
    required this.isOpen,
    required this.activeTab,
    required this.onSelectTab,
    required this.logBuffer,
    this.agentRegistry,
    this.activeSession,
    this.focusedReviewToolCallId,
    this.reviewFocusRevision = 0,
    this.onInspectDiff,
    this.previewRequest,
    this.onOpenFileLink,
    this.onOpenImageLightbox,
    this.settings,
    this.onOpenAllUsage,
    this.showLogTab = false,
    this.width = expandedWidth,
    this.isResizing = false,
    this.elevatedOverlay = false,
  });

  static const double expandedWidth = 420;
  static const double minWidth = 280;
  static const double maxWidth = 1200;

  final bool isOpen;
  final ContextPanelTab activeTab;
  final ValueChanged<ContextPanelTab> onSelectTab;
  final LogBuffer logBuffer;
  final AgentRegistry? agentRegistry;
  final SessionController? activeSession;
  final String? focusedReviewToolCallId;
  final int reviewFocusRevision;
  final ValueChanged<String>? onInspectDiff;
  final FilePreviewRequest? previewRequest;
  final ValueChanged<FileLinkTarget>? onOpenFileLink;
  final void Function(String pathOrUrl, {Uint8List? bytes, String? displayName})?
  onOpenImageLightbox;
  final AppSettings? settings;
  final VoidCallback? onOpenAllUsage;

  /// Controlled by `Settings → Developer diagnostics` (OFF by default).
  final bool showLogTab;
  final double width;
  final bool isResizing;
  final bool elevatedOverlay;

  @override
  State<ContextPanel> createState() => _ContextPanelState();
}

final class _ContextPanelState extends State<ContextPanel> {
  final GlobalKey _focusSwitcherKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _maybeRefreshActiveQuota();
  }

  @override
  void didUpdateWidget(covariant ContextPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final openedUsage =
        widget.isOpen &&
        widget.activeTab == ContextPanelTab.usage &&
        (!oldWidget.isOpen ||
            oldWidget.activeTab != ContextPanelTab.usage ||
            oldWidget.activeSession?.state.agentProfileId !=
                widget.activeSession?.state.agentProfileId);
    if (openedUsage) {
      _maybeRefreshActiveQuota();
    }
  }

  void _maybeRefreshActiveQuota() {
    if (!widget.isOpen || widget.activeTab != ContextPanelTab.usage) return;
    final registry = widget.agentRegistry;
    if (registry == null) return;
    final agentId =
        widget.activeSession?.state.agentProfileId ?? registry.defaultAgentId;
    final ws = widget.activeSession?.state.workspacePath;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(registry.refreshQuota(agentId, workingDirectory: ws));
    });
  }

  Future<void> _openViewSwitcher({
    required int diffCount,
    required PlanProgress progress,
    required int changeCount,
    required String? usageBadge,
    required int logCount,
  }) async {
    final triggerBox =
        _focusSwitcherKey.currentContext?.findRenderObject() as RenderBox?;
    if (triggerBox == null) return;

    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final topLeft = triggerBox.localToGlobal(Offset.zero, ancestor: overlay);
    final triggerRect = topLeft & triggerBox.size;
    final screenSize = overlay.size;
    const menuWidth = 248.0;
    const edgeMargin = 12.0;
    final left = triggerRect.left.clamp(
      edgeMargin,
      (screenSize.width - menuWidth - edgeMargin).clamp(
        edgeMargin,
        double.infinity,
      ),
    );
    final isMac = Platform.isMacOS;
    final mod = isMac ? '⌘' : 'Ctrl+';

    final chosen = await showGeneralDialog<ContextPanelTab>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss panel view switcher',
      barrierColor: Colors.transparent,
      transitionDuration: PolyglotMotion.fast(context),
      pageBuilder: (dialogContext, _, _) {
        final colors = dialogContext.colors;
        final isDark = dialogContext.isDark;
        return Stack(
          children: [
            Positioned(
              left: left,
              top: triggerRect.bottom + 6,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: menuWidth,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.bgElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.borderSubtle.withValues(alpha: 0.55),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.48 : 0.14,
                        ),
                        offset: const Offset(0, 10),
                        blurRadius: 28,
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 5),
                        child: Text(
                          'CONTEXT PANEL VIEW',
                          style: PolyglotTypography.mono(
                            colors.textMuted,
                            size: 10,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ),
                      _SwitcherRow(
                        tab: ContextPanelTab.review,
                        label: 'Review',
                        badge: diffCount > 0 ? '$diffCount' : null,
                        shortcut: '${mod}1',
                        selected: widget.activeTab == ContextPanelTab.review,
                        onTap: () => Navigator.of(
                          dialogContext,
                        ).pop(ContextPanelTab.review),
                      ),
                      _SwitcherRow(
                        tab: ContextPanelTab.plan,
                        label: 'Plan',
                        badge: progress.isNotEmpty
                            ? '${progress.completed}/${progress.total}'
                            : null,
                        shortcut: '${mod}2',
                        selected: widget.activeTab == ContextPanelTab.plan,
                        onTap: () => Navigator.of(
                          dialogContext,
                        ).pop(ContextPanelTab.plan),
                      ),
                      _SwitcherRow(
                        tab: ContextPanelTab.changes,
                        label: 'Changes',
                        badge: changeCount > 0 ? '$changeCount' : null,
                        shortcut: '${mod}3',
                        selected: widget.activeTab == ContextPanelTab.changes,
                        onTap: () => Navigator.of(
                          dialogContext,
                        ).pop(ContextPanelTab.changes),
                      ),
                      _SwitcherRow(
                        tab: ContextPanelTab.preview,
                        label: 'Preview',
                        badge: widget.previewRequest != null ? '1' : null,
                        shortcut: '${mod}5',
                        selected: widget.activeTab == ContextPanelTab.preview,
                        onTap: () => Navigator.of(
                          dialogContext,
                        ).pop(ContextPanelTab.preview),
                      ),
                      _SwitcherRow(
                        tab: ContextPanelTab.usage,
                        label: 'Usage',
                        badge: usageBadge,
                        shortcut: '${mod}4',
                        selected: widget.activeTab == ContextPanelTab.usage,
                        onTap: () => Navigator.of(
                          dialogContext,
                        ).pop(ContextPanelTab.usage),
                      ),
                      if (widget.showLogTab)
                        _SwitcherRow(
                          tab: ContextPanelTab.log,
                          label: 'Log',
                          badge: logCount > 0 ? '$logCount' : null,
                          shortcut: isMac ? '⌘⇧L' : 'Ctrl+Shift+L',
                          selected: widget.activeTab == ContextPanelTab.log,
                          onTap: () => Navigator.of(
                            dialogContext,
                          ).pop(ContextPanelTab.log),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: PolyglotMotion.easeOut,
        );
        return FadeTransition(
          opacity: curved,
          child: AnimatedBuilder(
            animation: curved,
            builder: (context, inner) => Transform.translate(
              offset: Offset(0, -5 * (1 - curved.value)),
              child: inner,
            ),
            child: child,
          ),
        );
      },
    );

    if (chosen != null) {
      widget.onSelectTab(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedContainer(
      duration: widget.isResizing
          ? Duration.zero
          : PolyglotMotion.normal(context),
      curve: PolyglotMotion.easeOut,
      width: widget.isOpen ? widget.width : 0,
      decoration: BoxDecoration(
        boxShadow: widget.elevatedOverlay && widget.isOpen
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  offset: const Offset(-6, 0),
                  blurRadius: 24,
                  spreadRadius: -4,
                ),
              ]
            : null,
      ),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: widget.width,
          maxWidth: widget.width,
          child: ExcludeFocus(
            excluding: !widget.isOpen,
            child: IgnorePointer(
              ignoring: !widget.isOpen,
              child: AnimatedOpacity(
                opacity: widget.isOpen ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: Container(
                  width: widget.width,
                  decoration: BoxDecoration(
                    color: colors.bgSubtle,
                    border: Border(
                      left: BorderSide(
                        color: colors.borderSubtle.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  child: widget.activeSession != null
                      ? ListenableBuilder(
                          listenable: widget.activeSession!,
                          builder: (context, _) => _buildBody(
                            context,
                            colors,
                            widget.activeSession!.state,
                          ),
                        )
                      : _buildBody(context, colors, null),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    PolyglotColors colors,
    SessionSnapshot? state,
  ) {
    final diffs = state?.allDiffs ?? const <SessionDiffEntry>[];
    final plan = state?.plan ?? const [];
    final progress =
        state?.planProgress ??
        const PlanProgress(completed: 0, inProgress: 0, total: 0);
    final changes = state?.touchedFiles ?? const <SessionFileChange>[];
    final usage = state?.usage ?? const SessionUsage();
    final activeAgentId =
        state?.agentProfileId ?? widget.agentRegistry?.defaultAgentId ?? 'agy';
    final activeQuota = widget.agentRegistry?.quotaFor(activeAgentId);
    final String? usageBadge = usage.contextSize > 0
        ? '${((usage.contextUsed / usage.contextSize).clamp(0.0, 1.0) * 100).round()}%'
        : (activeQuota != null &&
                  activeQuota.groups.isNotEmpty &&
                  activeQuota.groups.first.buckets.isNotEmpty
              ? '${activeQuota.groups.first.buckets.first.remainingPercent}%'
              : null);

    final effectiveTab =
        (!widget.showLogTab && widget.activeTab == ContextPanelTab.log)
        ? ContextPanelTab.plan
        : widget.activeTab;

    final (activeLabel, activeBadge) = switch (effectiveTab) {
      ContextPanelTab.review => (
        'Review',
        diffs.isNotEmpty ? '${diffs.length}' : null,
      ),
      ContextPanelTab.plan => (
        'Plan',
        progress.isNotEmpty ? '${progress.completed}/${progress.total}' : null,
      ),
      ContextPanelTab.changes => (
        'Changes',
        changes.isNotEmpty ? '${changes.length}' : null,
      ),
      ContextPanelTab.preview => (
        'Preview',
        widget.previewRequest?.lineRangeLabel,
      ),
      ContextPanelTab.usage => ('Usage', usageBadge),
      ContextPanelTab.log => ('Log', null),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Progressive-exposure single-focus header: active view switcher on
        // the left, quiet icon-only quick-jumps for other populated views on right.
        SizedBox(
          height: 44,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth;
              final compact = maxWidth < 340;
              final showTrailingLabels = maxWidth >= 400;
              final hPad = compact ? 8.0 : 12.0;
              final gap = compact ? 2.0 : 4.0;
              final innerWidth = (maxWidth - (hPad * 2)).clamp(
                0.0,
                double.infinity,
              );
              final maxQuickJumpsWidth = (innerWidth - 116).clamp(
                0.0,
                double.infinity,
              );

              final quickJumps = <Widget>[
                if (effectiveTab != ContextPanelTab.review && diffs.isNotEmpty)
                  _QuickJumpButton(
                    tooltip: 'Review (${diffs.length} diffs)',
                    compact: compact,
                    icon: Icon(
                      PolyglotIcons.diff,
                      size: 13.5,
                      color: colors.textMuted,
                    ),
                    trailing: StatusDot(
                      color: diffs.any((d) => d.isPending)
                          ? colors.accentSecondary
                          : colors.statusOk,
                      size: 5,
                    ),
                    onTap: () => widget.onSelectTab(ContextPanelTab.review),
                  ),
                if (effectiveTab != ContextPanelTab.plan && progress.isNotEmpty)
                  _QuickJumpButton(
                    tooltip: 'Plan (${progress.completed}/${progress.total})',
                    compact: compact,
                    icon: PlanRouteIcon(color: colors.textMuted, size: 13.5),
                    trailing: showTrailingLabels
                        ? Text(
                            '${progress.completed}/${progress.total}',
                            style: PolyglotTypography.monoBadge(
                              colors.textMuted,
                              size: 10,
                              weight: FontWeight.w400,
                            ),
                          )
                        : null,
                    onTap: () => widget.onSelectTab(ContextPanelTab.plan),
                  ),
                if (effectiveTab != ContextPanelTab.changes &&
                    changes.isNotEmpty)
                  _QuickJumpButton(
                    tooltip: 'Changes (${changes.length} files)',
                    compact: compact,
                    icon: Icon(
                      PolyglotIcons.changes,
                      size: 13.5,
                      color: colors.textMuted,
                    ),
                    trailing: showTrailingLabels
                        ? Text(
                            '${changes.length}',
                            style: PolyglotTypography.monoBadge(
                              colors.textMuted,
                              size: 10,
                              weight: FontWeight.w400,
                            ),
                          )
                        : null,
                    onTap: () => widget.onSelectTab(ContextPanelTab.changes),
                  ),
                if (effectiveTab != ContextPanelTab.preview &&
                    widget.previewRequest != null)
                  _QuickJumpButton(
                    tooltip: 'Preview',
                    compact: compact,
                    icon: Icon(
                      PolyglotIcons.file,
                      size: 13.5,
                      color: colors.accentPrimary,
                    ),
                    onTap: () => widget.onSelectTab(ContextPanelTab.preview),
                  ),
                if (effectiveTab != ContextPanelTab.usage)
                  _QuickJumpButton(
                    tooltip: usageBadge != null
                        ? 'Usage ($usageBadge)'
                        : 'Usage & subscription limits',
                    compact: compact,
                    icon: usage.contextSize > 0
                        ? OrbitalContextRing(
                            fraction: (usage.contextUsed / usage.contextSize)
                                .clamp(0.0, 1.0),
                            size: 13.5,
                          )
                        : Icon(
                            PolyglotIcons.usage,
                            size: 13.5,
                            color: colors.textMuted,
                          ),
                    trailing: showTrailingLabels && usageBadge != null
                        ? Text(
                            usageBadge,
                            style: PolyglotTypography.monoBadge(
                              colors.textMuted,
                              size: 10,
                              weight: FontWeight.w400,
                            ),
                          )
                        : null,
                    onTap: () => widget.onSelectTab(ContextPanelTab.usage),
                  ),
              ];

              return Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _FocusViewTrigger(
                          key: _focusSwitcherKey,
                          tab: effectiveTab,
                          label: activeLabel,
                          badge: activeBadge,
                          compact: compact,
                          onTap: () => _openViewSwitcher(
                            diffCount: diffs.length,
                            progress: progress,
                            changeCount: changes.length,
                            usageBadge: usageBadge,
                            logCount: widget.logBuffer.entries.length,
                          ),
                        ),
                      ),
                    ),
                    if (quickJumps.isNotEmpty)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: maxQuickJumpsWidth,
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < quickJumps.length; i++) ...[
                                if (i > 0) SizedBox(width: gap),
                                quickJumps[i],
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: colors.borderSubtle.withValues(alpha: 0.35),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (effectiveTab != ContextPanelTab.preview)
                switch (effectiveTab) {
                  ContextPanelTab.review => ReviewTab(
                    diffs: diffs,
                    workspacePath: state?.workspacePath,
                    focusedToolCallId: widget.focusedReviewToolCallId,
                    focusRevision: widget.reviewFocusRevision,
                    settings: widget.settings,
                  ),
                  ContextPanelTab.plan => PlanTab(
                    entries: plan,
                    progress: progress,
                  ),
                  ContextPanelTab.changes => ChangesTab(
                    changes: changes,
                    workspacePath: state?.workspacePath,
                    settings: widget.settings,
                    onInspectDiff: (toolCallId) =>
                        widget.onInspectDiff?.call(toolCallId),
                    onPreviewFile: (path) => widget.onOpenFileLink?.call(
                      FileLinkTarget(
                        path: DesktopWindow.resolveLocalPath(
                          path,
                          workspacePath: state?.workspacePath,
                        ),
                      ),
                    ),
                  ),
                  ContextPanelTab.usage => ContextUsageTab(
                    agentRegistry: widget.agentRegistry,
                    session: state,
                    onOpenAllUsage: widget.onOpenAllUsage,
                  ),
                  ContextPanelTab.log => LogTab(
                    logBuffer: widget.logBuffer,
                    showHeader: false,
                  ),
                  ContextPanelTab.preview => const SizedBox.shrink(),
                },
              if (widget.previewRequest != null ||
                  effectiveTab == ContextPanelTab.preview)
                Offstage(
                  key: const ValueKey<String>('context-preview-pane'),
                  offstage: effectiveTab != ContextPanelTab.preview,
                  child: ExcludeFocus(
                    excluding: effectiveTab != ContextPanelTab.preview,
                    child: FilePreviewPane(
                      request: widget.previewRequest,
                      settings: widget.settings,
                      onOpenFileLink: (target) =>
                          widget.onOpenFileLink?.call(target),
                      onOpenImageLightbox:
                          (pathOrUrl, {bytes, displayName}) =>
                              widget.onOpenImageLightbox?.call(
                                pathOrUrl,
                                bytes: bytes,
                                displayName: displayName,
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

Widget _tabIcon(ContextPanelTab tab, Color color, double size) => switch (tab) {
  ContextPanelTab.review => Icon(PolyglotIcons.diff, size: size, color: color),
  ContextPanelTab.plan => PlanRouteIcon(color: color, size: size),
  ContextPanelTab.changes => Icon(
    PolyglotIcons.changes,
    size: size,
    color: color,
  ),
  ContextPanelTab.preview => Icon(
    PolyglotIcons.file,
    size: size,
    color: color,
  ),
  ContextPanelTab.usage => Icon(
    PolyglotIcons.usage,
    size: size,
    color: color,
  ),
  ContextPanelTab.log => Icon(PolyglotIcons.terminal, size: size, color: color),
};

final class _FocusViewTrigger extends StatefulWidget {
  const _FocusViewTrigger({
    super.key,
    required this.tab,
    required this.label,
    required this.onTap,
    this.badge,
    this.compact = false,
  });

  final ContextPanelTab tab;
  final String label;
  final String? badge;
  final VoidCallback onTap;
  final bool compact;

  @override
  State<_FocusViewTrigger> createState() => _FocusViewTriggerState();
}

final class _FocusViewTriggerState extends State<_FocusViewTrigger> {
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
        child: AnimatedContainer(
          duration: PolyglotMotion.fast(context),
          curve: PolyglotMotion.easeOut,
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 6 : 8,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: _hovered
                ? colors.bgHover
                : colors.bgHover.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _tabIcon(widget.tab, colors.accentPrimary, 13.5),
              SizedBox(width: widget.compact ? 5 : 7),
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.uiLabel(
                          colors.textPrimary,
                          size: 12.5,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (widget.badge != null) ...[
                      SizedBox(width: widget.compact ? 4 : 6),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: widget.compact ? 46 : 72,
                        ),
                        child: Text(
                          widget.badge!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PolyglotTypography.monoBadge(
                            colors.accentPrimary,
                            size: 11,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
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

final class _QuickJumpButton extends StatefulWidget {
  const _QuickJumpButton({
    required this.tooltip,
    required this.icon,
    this.trailing,
    this.compact = false,
    required this.onTap,
  });

  final String tooltip;
  final Widget icon;
  final Widget? trailing;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_QuickJumpButton> createState() => _QuickJumpButtonState();
}

final class _QuickJumpButtonState extends State<_QuickJumpButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: PolyglotMotion.fast(context),
            curve: PolyglotMotion.easeOut,
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 4 : 6,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: _hovered ? colors.bgHover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                widget.icon,
                if (widget.trailing != null) ...[
                  SizedBox(width: widget.compact ? 3 : 4),
                  widget.trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _SwitcherRow extends StatefulWidget {
  const _SwitcherRow({
    required this.tab,
    required this.label,
    required this.shortcut,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final ContextPanelTab tab;
  final String label;
  final String? badge;
  final String shortcut;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SwitcherRow> createState() => _SwitcherRowState();
}

final class _SwitcherRowState extends State<_SwitcherRow> {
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
                        ? colors.bgAccentSubtle.withValues(alpha: 0.65)
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                _tabIcon(
                  widget.tab,
                  widget.selected ? colors.accentPrimary : colors.textSecondary,
                  14,
                ),
                const SizedBox(width: 9),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      widget.label,
                      style: PolyglotTypography.uiLabel(
                        colors.textPrimary,
                        size: 12.5,
                        weight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    if (widget.badge != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        widget.badge!,
                        style: PolyglotTypography.monoBadge(
                          widget.selected
                              ? colors.accentPrimary
                              : colors.textMuted,
                          size: 11,
                        ),
                      ),
                    ],
                  ],
                ),
                const Spacer(),
                Text(
                  widget.shortcut,
                  style: PolyglotTypography.monoBadge(
                    colors.textMuted,
                    size: 10,
                    weight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
