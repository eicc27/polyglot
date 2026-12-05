import 'package:acp/acp.dart';
import 'package:material_ui/material_ui.dart';

import '../../../agents/agent_adapter.dart';
import '../../../agents/agent_registry.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/provider_icon.dart';

/// Neutral per-agent ACP `authenticate` dialog (`03B` spec).
///
/// Presents all offered auth methods (e.g., ChatGPT Subscription OAuth vs
/// OpenAI API Key) equally with zero opinionated "Recommended" badge and calm
/// tonal surfaces.
final class AgentAuthDialog extends StatefulWidget {
  const AgentAuthDialog({
    super.key,
    required this.adapter,
    required this.agentRegistry,
    this.workingDirectory,
  });

  final AgentAdapter adapter;
  final AgentRegistry agentRegistry;
  final String? workingDirectory;

  static Future<bool?> show(
    BuildContext context, {
    required AgentAdapter adapter,
    required AgentRegistry agentRegistry,
    String? workingDirectory,
  }) => showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss sign-in dialog',
    barrierColor: Colors.black.withValues(alpha: 0.4),
    transitionDuration: PolyglotMotion.fast(context),
    pageBuilder: (_, _, _) => AgentAuthDialog(
      adapter: adapter,
      agentRegistry: agentRegistry,
      workingDirectory: workingDirectory,
    ),
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: PolyglotMotion.easeOut,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );

  @override
  State<AgentAuthDialog> createState() => _AgentAuthDialogState();
}

final class _AgentAuthDialogState extends State<AgentAuthDialog> {
  late List<AuthMethod> _methods;
  late String _selectedId;
  bool _running = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cached = widget.agentRegistry.capabilitiesFor(widget.adapter.id);
    _methods = cached != null && cached.authMethods.isNotEmpty
        ? cached.authMethods
        : const [
            AuthMethod(
              id: 'chat-gpt',
              name: 'ChatGPT Subscription (OAuth)',
              description:
                  'Sign in with your ChatGPT Plus / Pro account in the browser.',
            ),
            AuthMethod(
              id: 'api-key',
              name: 'OpenAI API Key',
              description:
                  'Use a pay-as-you-go OPENAI_API_KEY from your system keychain.',
            ),
          ];
    _selectedId = _methods.first.id;
  }

  Future<void> _continue() async {
    setState(() {
      _running = true;
      _error = null;
    });
    final err = await widget.agentRegistry.runAuthenticate(
      agentId: widget.adapter.id,
      methodId: _selectedId,
      workingDirectory: widget.workingDirectory,
    );
    if (!mounted) return;
    if (err == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _running = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          decoration: BoxDecoration(
            color: colors.bgSubtle,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colors.borderSubtle.withValues(alpha: 0.75),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: context.isDark ? 0.45 : 0.16,
                ),
                offset: const Offset(0, 16),
                blurRadius: 36,
                spreadRadius: -6,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.bgElevated,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Center(
                      child: ProviderIcon(
                        kind: widget.adapter.providerKind,
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sign in to ${widget.adapter.name}',
                          style: PolyglotTypography.uiLabel(
                            colors.textPrimary,
                            size: 14,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Choose an authentication method',
                          style: PolyglotTypography.uiLabel(
                            colors.textMuted,
                            size: 11,
                            weight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: _running ? null : () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          PolyglotIcons.close,
                          size: 15,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < _methods.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _NeutralAuthOptionCard(
                  method: _methods[i],
                  selected: _methods[i].id == _selectedId,
                  onTap: _running
                      ? null
                      : () => setState(() => _selectedId = _methods[i].id),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.statusDanger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _error!,
                    style: PolyglotTypography.uiLabel(
                      colors.statusDanger,
                      size: 11.5,
                      weight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: _running
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colors.bgElevated,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Cancel',
                          style: PolyglotTypography.uiLabel(
                            colors.textSecondary,
                            size: 11.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: _running ? null : _continue,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colors.accentPrimary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _running ? 'Signing in…' : 'Continue →',
                          style: PolyglotTypography.uiLabel(
                            colors.accentOnPrimary,
                            size: 11.5,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _NeutralAuthOptionCard extends StatelessWidget {
  const _NeutralAuthOptionCard({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final AuthMethod method;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MouseRegion(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: colors.bgElevated,
            borderRadius: BorderRadius.circular(10),
            border: selected
                ? Border.all(
                    color: colors.statusOk.withValues(alpha: 0.78),
                    width: 1.2,
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? colors.statusOk : Colors.transparent,
                      border: selected
                          ? null
                          : Border.all(
                              color: colors.textMuted.withValues(alpha: 0.7),
                              width: 1.4,
                            ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      method.name,
                      style: PolyglotTypography.uiLabel(
                        colors.textPrimary,
                        size: 12.5,
                        weight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (method.description != null &&
                  method.description!.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  method.description!,
                  style: PolyglotTypography.uiLabel(
                    colors.textSecondary,
                    size: 11.5,
                    weight: FontWeight.w400,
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
