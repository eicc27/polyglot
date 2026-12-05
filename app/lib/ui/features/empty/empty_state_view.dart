import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../agents/agent_detector.dart';
import '../../../services/workspace_service.dart';
import '../../design/atmosphere_backdrop.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import '../composer/composer_bar.dart';

/// Calm aerospace Empty State with prominent Hero Composer and slim quiet
/// bottom auto-detection strip (expands only when sign-in / setup is needed).
final class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.composerController,
    required this.composerFocusNode,
    required this.agentName,
    required this.workspacePath,
    required this.recentWorkspaces,
    required this.detection,
    required this.isDetecting,
    required this.showAutoDetectStrip,
    required this.onSelectWorkspace,
    required this.onSubmitPrompt,
    required this.onRetryDetect,
    required this.onOpenSettings,
    required this.onOpenLog,
    required this.onDismissStrip,
  });

  final TextEditingController composerController;
  final FocusNode composerFocusNode;
  final String agentName;
  final String? workspacePath;
  final List<WorkspaceEntry> recentWorkspaces;
  final AgentDetectionResult? detection;
  final bool isDetecting;
  final bool showAutoDetectStrip;
  final ValueChanged<String> onSelectWorkspace;
  final ValueChanged<String> onSubmitPrompt;
  final VoidCallback onRetryDetect;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenLog;
  final VoidCallback onDismissStrip;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final needsAttention =
        detection != null &&
        (!detection!.installed ||
            detection!.authStatus == AgentAuthStatus.notSignedIn);

    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const EmptyStateAtmosphere(),
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 36,
                    vertical: 32,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SupernovaCompassMark(
                          accentColor: colors.accentPrimary,
                          goldColor: colors.accentSecondary,
                          size: 36,
                        ),
                        const SizedBox(height: 14),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'What shall we ',
                                style: PolyglotTypography.displayHero(
                                  colors.textPrimary,
                                ),
                              ),
                              TextSpan(
                                text: 'chart',
                                style: PolyglotTypography.displayHero(
                                  colors.accentPrimary,
                                  style: FontStyle.italic,
                                ),
                              ),
                              TextSpan(
                                text: ' today?',
                                style: PolyglotTypography.displayHero(
                                  colors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        ComposerBar(
                          controller: composerController,
                          focusNode: composerFocusNode,
                          heroMode: true,
                          agentName: agentName,
                          isAgentReady: detection?.isReady ?? true,
                          isBusy: false,
                          workspacePath: workspacePath,
                          recentWorkspaces: recentWorkspaces,
                          onSelectWorkspace: onSelectWorkspace,
                          onSubmit: onSubmitPrompt,
                          onStop: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (showAutoDetectStrip || needsAttention)
          _AutoDetectFooterStrip(
            detection: detection,
            isDetecting: isDetecting,
            needsAttention: needsAttention,
            onRetry: onRetryDetect,
            onOpenSettings: onOpenSettings,
            onOpenLog: onOpenLog,
            onDismiss: onDismissStrip,
          ),
      ],
    );
  }
}

final class _AutoDetectFooterStrip extends StatelessWidget {
  const _AutoDetectFooterStrip({
    required this.detection,
    required this.isDetecting,
    required this.needsAttention,
    required this.onRetry,
    required this.onOpenSettings,
    required this.onOpenLog,
    required this.onDismiss,
  });

  final AgentDetectionResult? detection;
  final bool isDetecting;
  final bool needsAttention;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenLog;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    // Expanded actionable callout ONLY when agent is missing or not signed in
    if (needsAttention && detection != null) {
      final result = detection!;
      final loginCmd =
          result.profile.loginCommandHint ?? result.profile.command;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: colors.bgElevated,
          border: Border(
            top: BorderSide(
              color: colors.statusDanger.withValues(alpha: 0.45),
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(PolyglotIcons.alert, size: 17, color: colors.statusDanger),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    result.installed
                        ? '${result.profile.name} needs sign-in'
                        : '${result.profile.name} executable not found',
                    style: PolyglotTypography.uiLabel(
                      colors.textPrimary,
                      size: 12.5,
                      weight: FontWeight.w600,
                    ),
                  ),
                  if (result.fixHint != null)
                    Text(
                      result.fixHint!,
                      style: PolyglotTypography.uiLabel(
                        colors.textSecondary,
                        size: 11.5,
                        weight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
            ),
            if (result.installed) ...[
              _CopyLoginCommandChip(command: loginCmd),
              const SizedBox(width: 8),
            ],
            SizedBox(
              height: 28,
              child: PolyglotChip(
                onTap: onOpenSettings,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                borderRadius: 7,
                backgroundColor: colors.bgHover,
                child: Center(
                  child: Text(
                    'Settings',
                    style: PolyglotTypography.uiLabel(
                      colors.textSecondary,
                      size: 11.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 28,
              child: PolyglotChip(
                onTap: onRetry,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                borderRadius: 7,
                backgroundColor: colors.accentPrimary,
                child: Center(
                  child: Text(
                    'Retry',
                    style: PolyglotTypography.uiLabel(
                      colors.accentOnPrimary,
                      size: 11.5,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Quiet, subordinate 34px bottom status strip when healthy or probing
    final result = detection;
    final statusColor = isDetecting
        ? colors.accentSecondary
        : (result?.authStatus == AgentAuthStatus.signedIn
              ? colors.statusOk
              : colors.textMuted);
    final statusText = isDetecting
        ? 'Checking local Antigravity (agy)…'
        : switch (result) {
            null => 'Agent status pending',
            AgentDetectionResult(
              authStatus: AgentAuthStatus.signedIn,
              :final version,
            ) =>
              'Signed in & ready${version != null ? '' : ''}',
            AgentDetectionResult() =>
              result.statusDetail ?? 'Installed (sign-in unverified)',
          };

    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        border: Border(top: BorderSide(color: colors.borderSubtle)),
      ),
      child: Row(
        children: [
          StatusDot(color: statusColor, size: 6, pulsing: isDetecting),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  result != null ? 'Detected ${result.profile.name}' : 'Agents',
                  style: PolyglotTypography.uiLabel(
                    colors.textSecondary,
                    size: 11.5,
                  ),
                ),
                if (result?.version != null) ...[
                  const SizedBox(width: 7),
                  Text(
                    'agy ${result!.version}',
                    style: PolyglotTypography.monoBadge(
                      colors.textMuted,
                      size: 10.5,
                      weight: FontWeight.w400,
                    ),
                  ),
                ],
                const SizedBox(width: 7),
                Text(
                  '·',
                  style: PolyglotTypography.uiLabel(
                    colors.textMuted,
                    size: 11.5,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.uiLabel(
                      result?.authStatus == AgentAuthStatus.signedIn
                          ? colors.statusOk
                          : colors.textMuted,
                      size: 11.5,
                      weight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _StripLink(label: 'Log', onTap: onOpenLog),
          const SizedBox(width: 14),
          _StripLink(label: 'Configure', onTap: onOpenSettings),
          const SizedBox(width: 14),
          _StripLink(label: 'Dismiss', onTap: onDismiss),
        ],
      ),
    );
  }
}

final class _CopyLoginCommandChip extends StatefulWidget {
  const _CopyLoginCommandChip({required this.command});
  final String command;

  @override
  State<_CopyLoginCommandChip> createState() => _CopyLoginCommandChipState();
}

final class _CopyLoginCommandChipState extends State<_CopyLoginCommandChip> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.command));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      height: 28,
      child: PolyglotChip(
        onTap: _copy,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        borderRadius: 7,
        backgroundColor: colors.bgCanvas,
        borderColor: colors.borderSubtle,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_copied) ...[
              Icon(PolyglotIcons.check, size: 12, color: colors.statusOk),
              const SizedBox(width: 4),
            ],
            Text(
              _copied ? 'Copied' : 'Copy "${widget.command}"',
              style: PolyglotTypography.monoBadge(
                _copied ? colors.statusOk : colors.accentPrimary,
                size: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _StripLink extends StatefulWidget {
  const _StripLink({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_StripLink> createState() => _StripLinkState();
}

final class _StripLinkState extends State<_StripLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Text(
          widget.label,
          style: PolyglotTypography.uiLabel(
            _hovered ? colors.textPrimary : colors.textMuted,
            size: 11.5,
            weight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
