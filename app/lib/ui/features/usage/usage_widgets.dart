import 'package:acp/acp.dart';
import 'package:material_ui/material_ui.dart';

import '../../../agents/agent_adapter.dart';
import '../../../agents/agent_quota.dart';
import '../../../agents/agent_registry.dart';
import '../../../session/transcript_models.dart';
import '../../design/aerospace_icons.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/provider_icon.dart';

/// Compact human-readable token formatter (`840`, `14.2k`, `200k`, `1.2M`).
String formatCompactTokens(int count) {
  if (count >= 1000000) {
    final m = count / 1000000;
    return '${m.toStringAsFixed(count % 1000000 == 0 ? 0 : 1)}M';
  }
  if (count >= 1000) {
    final k = count / 1000;
    return '${k.toStringAsFixed(count >= 100000 || count % 1000 == 0 ? 0 : 1)}k';
  }
  return '$count';
}

/// Relative timestamp formatter for quota snapshot freshness.
String formatQuotaUpdatedAt(DateTime fetchedAt, DateTime now) {
  final diff = now.difference(fetchedAt);
  if (diff.isNegative || diff.inMinutes < 1) return 'Updated just now';
  if (diff.inHours < 1) return 'Updated ${diff.inMinutes}m ago';
  if (diff.inDays < 1) return 'Updated ${diff.inHours}h ago';
  return 'Updated ${diff.inDays}d ago';
}

/// Semantic quota health color based on fraction remaining (`0.0..1.0`).
Color quotaRemainingColor(PolyglotColors colors, double remainingFraction) {
  if (remainingFraction <= 0.15) return colors.statusDanger;
  if (remainingFraction <= 0.35) return colors.accentSecondary;
  return colors.statusOk;
}

/// Single subscription rate-limit bar (`5-hour limit`, `Weekly limit`, etc.).
final class QuotaBucketRow extends StatelessWidget {
  const QuotaBucketRow({
    super.key,
    required this.bucket,
    this.now,
  });

  final AgentQuotaBucket bucket;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final clamped = bucket.remainingFraction.clamp(0.0, 1.0);
    final barColor = quotaRemainingColor(colors, clamped);
    final resetText = bucket.formattedReset(now ?? DateTime.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                bucket.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PolyglotTypography.uiLabel(
                  colors.textPrimary,
                  size: 12,
                  weight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${bucket.remainingPercent}% left',
              style: PolyglotTypography.mono(
                barColor,
                size: 11.5,
                weight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: isDark
                      ? colors.bgCanvas.withValues(alpha: 0.72)
                      : colors.borderSubtle.withValues(alpha: 0.65),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: clamped),
                  duration: PolyglotMotion.normal(context),
                  curve: PolyglotMotion.easeOut,
                  builder: (context, value, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: value.clamp(0.0, 1.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (resetText != null) ...[
          const SizedBox(height: 4),
          Text(
            resetText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PolyglotTypography.uiLabel(
              colors.textMuted,
              size: 11,
              weight: FontWeight.w400,
            ),
          ),
        ],
      ],
    );
  }
}

/// Calm tonal card rendering subscription quota windows (5h / weekly) for one
/// ACP provider — shared between `Settings → Usage` and the right `ContextPanel`.
final class ProviderQuotaCard extends StatelessWidget {
  const ProviderQuotaCard({
    super.key,
    required this.adapter,
    required this.snapshot,
    required this.isLoading,
    this.tierLabel,
    this.errorMessage,
    this.onRefresh,
    this.compact = false,
    this.now,
  });

  final AgentAdapter adapter;
  final AgentQuotaSnapshot? snapshot;
  final bool isLoading;
  final String? tierLabel;
  final String? errorMessage;
  final VoidCallback? onRefresh;
  final bool compact;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effectiveNow = now ?? DateTime.now();
    final effectiveTier = snapshot?.tierLabel ?? tierLabel;
    final metaParts = <String>[
      if (snapshot != null) formatQuotaUpdatedAt(snapshot!.fetchedAt, effectiveNow),
      if (!compact &&
          snapshot?.accountEmail != null &&
          snapshot!.accountEmail!.isNotEmpty)
        snapshot!.accountEmail!,
      if (snapshot?.creditsLabel != null && snapshot!.creditsLabel!.isNotEmpty)
        'Credits: ${snapshot!.creditsLabel}',
    ];

    return Container(
      padding: EdgeInsets.all(compact ? 13 : 15),
      decoration: BoxDecoration(
        color: colors.bgElevated,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Provider header
          Row(
            children: [
              Container(
                width: compact ? 28 : 32,
                height: compact ? 28 : 32,
                decoration: BoxDecoration(
                  color: colors.bgCanvas.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: ProviderIcon(
                    kind: adapter.providerKind,
                    size: compact ? 15 : 17,
                    branded: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            adapter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PolyglotTypography.uiLabel(
                              colors.textPrimary,
                              size: 13,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (effectiveTier != null && effectiveTier.isNotEmpty) ...[
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.bgSubtle,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              effectiveTier,
                              style: PolyglotTypography.uiLabel(
                                colors.textSecondary,
                                size: 10.5,
                                weight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        metaParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.uiLabel(
                          colors.textMuted,
                          size: 11,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (adapter.supportsSubscriptionQuota && onRefresh != null) ...[
                const SizedBox(width: 8),
                _QuotaRefreshChip(
                  isLoading: isLoading,
                  compact: compact,
                  onTap: isLoading ? null : onRefresh,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          // Card body
          if (!adapter.supportsSubscriptionQuota)
            Text(
              'Rolling 5-hour and weekly account limits are not exposed by this ACP server. Session context and token counts remain tracked in the Context Panel.',
              style: PolyglotTypography.uiLabel(
                colors.textMuted,
                size: 11.5,
                weight: FontWeight.w400,
              ).copyWith(height: 1.45),
            )
          else if (snapshot != null && snapshot!.hasBuckets) ...[
            if (errorMessage != null && errorMessage!.isNotEmpty) ...[
              _InlineNotice(
                icon: PolyglotIcons.alert,
                color: colors.accentSecondary,
                text: '$errorMessage (showing cached limits)',
              ),
              const SizedBox(height: 10),
            ],
            for (var gi = 0; gi < snapshot!.groups.length; gi++) ...[
              if (gi > 0) ...[
                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.borderSubtle.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 12),
              ],
              _QuotaGroupSection(
                group: snapshot!.groups[gi],
                showHeader: snapshot!.groups.length > 1,
                now: effectiveNow,
              ),
            ],
          ] else if (isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.7,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Checking ${adapter.name} subscription limits…',
                      style: PolyglotTypography.uiLabel(
                        colors.textMuted,
                        size: 11.5,
                        weight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (errorMessage != null && errorMessage!.isNotEmpty)
            _InlineNotice(
              icon: PolyglotIcons.alert,
              color: colors.accentSecondary,
              text: errorMessage!,
            )
          else
            Text(
              'Click Refresh to check current 5-hour and weekly quota windows.',
              style: PolyglotTypography.uiLabel(
                colors.textMuted,
                size: 11.5,
                weight: FontWeight.w400,
              ),
            ),
        ],
      ),
    );
  }
}

final class _QuotaGroupSection extends StatelessWidget {
  const _QuotaGroupSection({
    required this.group,
    required this.showHeader,
    required this.now,
  });

  final AgentQuotaGroup group;
  final bool showHeader;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              Text(
                group.name,
                style: PolyglotTypography.uiLabel(
                  colors.textSecondary,
                  size: 11.5,
                  weight: FontWeight.w600,
                ),
              ),
              if (group.modelsSummary != null &&
                  group.modelsSummary!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Tooltip(
                    message: group.modelsSummary!,
                    child: Text(
                      group.modelsSummary!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: PolyglotTypography.uiLabel(
                        colors.textMuted,
                        size: 10.5,
                        weight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 9),
        ],
        for (var i = 0; i < group.buckets.length; i++) ...[
          if (i > 0) const SizedBox(height: 11),
          QuotaBucketRow(bucket: group.buckets[i], now: now),
        ],
      ],
    );
  }
}

final class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 13.5, color: color),
      ),
      const SizedBox(width: 7),
      Expanded(
        child: Text(
          text,
          style: PolyglotTypography.uiLabel(
            context.colors.textSecondary,
            size: 11.5,
            weight: FontWeight.w400,
          ).copyWith(height: 1.4),
        ),
      ),
    ],
  );
}

final class _QuotaRefreshChip extends StatefulWidget {
  const _QuotaRefreshChip({
    required this.isLoading,
    required this.compact,
    required this.onTap,
  });

  final bool isLoading;
  final bool compact;
  final VoidCallback? onTap;

  @override
  State<_QuotaRefreshChip> createState() => _QuotaRefreshChipState();
}

final class _QuotaRefreshChipState extends State<_QuotaRefreshChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = widget.onTap != null && !widget.isLoading;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: PolyglotMotion.fast(context),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 7 : 9,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: (_hovered && enabled)
                ? colors.bgHover
                : colors.bgSubtle.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.isLoading)
                SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: colors.textMuted,
                  ),
                )
              else
                Icon(
                  PolyglotIcons.refresh,
                  size: 12.5,
                  color: colors.textSecondary,
                ),
              if (!widget.compact) ...[
                const SizedBox(width: 5),
                Text(
                  widget.isLoading ? 'Checking…' : 'Refresh',
                  style: PolyglotTypography.uiLabel(
                    colors.textSecondary,
                    size: 11.5,
                    weight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Current session context window and last-turn token breakdown card shown in
/// the Right Context Panel → `Usage` tab.
final class SessionTokenUsageCard extends StatelessWidget {
  const SessionTokenUsageCard({
    super.key,
    required this.usage,
    this.activeModelLabel,
  });

  final SessionUsage usage;
  final String? activeModelLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final hasContext = usage.contextSize > 0;
    final fraction = hasContext
        ? (usage.contextUsed / usage.contextSize).clamp(0.0, 1.0)
        : 0.0;
    final fillColor = fraction >= 0.9
        ? colors.statusDanger
        : (fraction >= 0.7 ? colors.accentSecondary : colors.statusOk);
    final TokenUsage? turn = usage.lastTurnUsage;
    final cachedTokens =
        (turn?.cachedReadTokens ?? 0) + (turn?.cachedWriteTokens ?? 0);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: colors.bgElevated,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (hasContext)
                OrbitalContextRing(fraction: fraction, size: 22)
              else
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colors.textMuted.withValues(alpha: 0.35),
                      width: 1.8,
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Context window',
                      style: PolyglotTypography.uiLabel(
                        colors.textPrimary,
                        size: 12.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      hasContext
                          ? '${formatCompactTokens(usage.contextUsed)} / ${formatCompactTokens(usage.contextSize)} tokens'
                          : (activeModelLabel != null
                                ? '$activeModelLabel · awaiting prompt'
                                : 'No tokens recorded yet'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PolyglotTypography.mono(
                        colors.textMuted,
                        size: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasContext) ...[
                const SizedBox(width: 8),
                Text(
                  '${(fraction * 100).round()}%',
                  style: PolyglotTypography.mono(
                    fillColor,
                    size: 12.5,
                    weight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          if (hasContext) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: isDark
                          ? colors.bgCanvas.withValues(alpha: 0.72)
                          : colors.borderSubtle.withValues(alpha: 0.65),
                    ),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: fraction),
                      duration: PolyglotMotion.normal(context),
                      curve: PolyglotMotion.easeOut,
                      builder: (context, value, _) => FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: value.clamp(0.0, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: fillColor,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (turn != null) ...[
            const SizedBox(height: 12),
            Text(
              'LAST TURN TOKENS',
              style: PolyglotTypography.uiLabel(
                colors.textMuted,
                size: 10,
                weight: FontWeight.w600,
              ).copyWith(letterSpacing: 0.7),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (turn.inputTokens != null)
                  _TokenMetricPill(
                    label: 'In',
                    value: formatCompactTokens(turn.inputTokens!),
                  ),
                if (turn.outputTokens != null)
                  _TokenMetricPill(
                    label: 'Out',
                    value: formatCompactTokens(turn.outputTokens!),
                  ),
                if (cachedTokens > 0)
                  _TokenMetricPill(
                    label: 'Cached',
                    value: formatCompactTokens(cachedTokens),
                  ),
                if ((turn.thoughtTokens ?? 0) > 0)
                  _TokenMetricPill(
                    label: 'Thought',
                    value: formatCompactTokens(turn.thoughtTokens!),
                  ),
                if (turn.totalTokens != null)
                  _TokenMetricPill(
                    label: 'Total',
                    value: formatCompactTokens(turn.totalTokens!),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

final class _TokenMetricPill extends StatelessWidget {
  const _TokenMetricPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: PolyglotTypography.uiLabel(
              colors.textMuted,
              size: 10.5,
              weight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            value,
            style: PolyglotTypography.mono(
              colors.textPrimary,
              size: 11,
              weight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Complete Right Context Panel `Usage` view: shows current session token &
/// context utilization alongside the active provider's 5-hour / weekly limits.
final class ContextUsageTab extends StatelessWidget {
  const ContextUsageTab({
    super.key,
    required this.agentRegistry,
    this.session,
    this.onOpenAllUsage,
  });

  final AgentRegistry? agentRegistry;
  final SessionSnapshot? session;
  final VoidCallback? onOpenAllUsage;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final registry = agentRegistry;
    final activeAgentId =
        session?.agentProfileId ?? registry?.defaultAgentId ?? 'agy';
    final adapter = registry?.adapterById(activeAgentId);

    Widget buildContent() {
      final quota = registry?.quotaFor(activeAgentId);
      final loading = registry?.isLoadingQuota(activeAgentId) ?? false;
      final error = registry?.quotaErrorFor(activeAgentId);
      final tierLabel =
          session?.activeTierLabel ?? registry?.tierLabelFor(activeAgentId);
      final activeModelLabel =
          session?.modelConfigOption?.currentLabel ??
          session?.models?.currentModelId;

      return SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'CURRENT SESSION',
              style: PolyglotTypography.uiLabel(
                colors.textMuted,
                size: 10,
                weight: FontWeight.w600,
              ).copyWith(letterSpacing: 0.7),
            ),
            const SizedBox(height: 8),
            SessionTokenUsageCard(
              usage: session?.usage ?? const SessionUsage(),
              activeModelLabel: activeModelLabel,
            ),
            if (adapter != null) ...[
              const SizedBox(height: 18),
              Text(
                'ACCOUNT LIMITS',
                style: PolyglotTypography.uiLabel(
                  colors.textMuted,
                  size: 10,
                  weight: FontWeight.w600,
                ).copyWith(letterSpacing: 0.7),
              ),
              const SizedBox(height: 8),
              ProviderQuotaCard(
                adapter: adapter,
                snapshot: quota,
                isLoading: loading,
                tierLabel: tierLabel,
                errorMessage: error,
                compact: true,
                onRefresh: () => registry?.refreshQuota(
                  adapter.id,
                  force: true,
                  workingDirectory: session?.workspacePath,
                ),
              ),
            ],
            if (onOpenAllUsage != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: _ViewAllProvidersLink(onTap: onOpenAllUsage!),
              ),
            ],
          ],
        ),
      );
    }

    if (registry == null) return buildContent();
    return ListenableBuilder(
      listenable: registry,
      builder: (context, _) => buildContent(),
    );
  }
}

final class _ViewAllProvidersLink extends StatefulWidget {
  const _ViewAllProvidersLink({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_ViewAllProvidersLink> createState() => _ViewAllProvidersLinkState();
}

final class _ViewAllProvidersLinkState extends State<_ViewAllProvidersLink> {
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
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: _hovered ? colors.bgHover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'View all providers in Settings',
                style: PolyglotTypography.uiLabel(
                  _hovered ? colors.textPrimary : colors.textSecondary,
                  size: 11.5,
                  weight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                PolyglotIcons.chevronRight,
                size: 13.5,
                color: _hovered ? colors.textPrimary : colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
