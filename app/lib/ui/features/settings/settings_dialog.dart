import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../../agents/agent_detector.dart';
import '../../../services/app_settings.dart';
import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';

/// M1 Settings sheet: agent executable path, default workspace, and theme/accent.
final class SettingsDialog extends StatefulWidget {
  const SettingsDialog({
    super.key,
    required this.settingsService,
    required this.detection,
    required this.onRecheckAgent,
  });

  final SettingsService settingsService;
  final AgentDetectionResult? detection;
  final Future<void> Function() onRecheckAgent;

  static Future<void> show(
    BuildContext context, {
    required SettingsService settingsService,
    required AgentDetectionResult? detection,
    required Future<void> Function() onRecheckAgent,
  }) {
    final duration = PolyglotMotion.normal(context);
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Settings',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: duration,
      pageBuilder: (_, _, _) => SettingsDialog(
        settingsService: settingsService,
        detection: detection,
        onRecheckAgent: onRecheckAgent,
      ),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: PolyglotMotion.easeOut,
          reverseCurve: Curves.easeInCubic,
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
  }

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

final class _SettingsDialogState extends State<SettingsDialog> {
  late final TextEditingController _agyPathController;
  late final TextEditingController _workspaceController;
  final FocusNode _agyFocusNode = FocusNode();
  final FocusNode _workspaceFocusNode = FocusNode();
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    final s = widget.settingsService.settings;
    _agyPathController = TextEditingController(
      text: s.executableOverrideFor('agy') ?? '',
    );
    _workspaceController = TextEditingController(
      text: s.defaultWorkspace ?? '',
    );
    _agyFocusNode.addListener(_onFocusChanged);
    _workspaceFocusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _agyFocusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _workspaceFocusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _agyPathController.dispose();
    _workspaceController.dispose();
    super.dispose();
  }

  Future<void> _saveAgyPathIfChanged(String raw) async {
    final next = raw.trim();
    final current =
        (widget.settingsService.settings.executableOverrideFor('agy') ?? '')
            .trim();
    if (next == current) return;
    await widget.settingsService.setAgentExecutablePath('agy', next);
    await _runRecheck();
  }

  Future<void> _saveWorkspaceIfChanged(String raw) async {
    final next = raw.trim();
    final current =
        (widget.settingsService.settings.defaultWorkspace ?? '').trim();
    if (next == current) return;
    await widget.settingsService.setDefaultWorkspace(next);
  }

  Future<void> _browseExecutable() async {
    final file = await openFile(confirmButtonText: 'Select Executable');
    if (file == null || !mounted) return;
    _agyPathController.text = file.path;
    await _saveAgyPathIfChanged(file.path);
  }

  Future<void> _browseWorkspace() async {
    final dir = await getDirectoryPath(
      initialDirectory: _workspaceController.text.trim().isNotEmpty
          ? _workspaceController.text.trim()
          : null,
      confirmButtonText: 'Select Default Workspace',
    );
    if (dir == null || !mounted) return;
    _workspaceController.text = dir;
    await _saveWorkspaceIfChanged(dir);
  }

  Future<void> _runRecheck() async {
    setState(() => _checking = true);
    try {
      await widget.onRecheckAgent();
    } finally {
      if (mounted) setState(() => _checking = false);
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
        constraints: const BoxConstraints(maxWidth: 620),
        child: Container(
          decoration: BoxDecoration(
            color: colors.bgCanvas,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.borderStrong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                offset: const Offset(0, 18),
                blurRadius: 42,
                spreadRadius: -6,
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: ListenableBuilder(
            listenable: widget.settingsService,
            builder: (context, _) {
              final settings = widget.settingsService.settings;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 18, 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Settings',
                                style: PolyglotTypography.displayTitle(
                                  colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Saved automatically to settings.json',
                                style: PolyglotTypography.uiLabel(
                                  colors.textMuted,
                                  size: 12,
                                  weight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PolyglotIconButton(
                          icon: PolyglotIcons.close,
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, thickness: 1, color: colors.borderSubtle),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildPathSection(
                            colors,
                            label: 'Agent executable path (agy)',
                            controller: _agyPathController,
                            focusNode: _agyFocusNode,
                            hintText:
                                widget.detection?.resolvedPath ??
                                'Auto-detect agy on PATH',
                            onCommit: (val) =>
                                unawaited(_saveAgyPathIfChanged(val)),
                            onBrowse: _browseExecutable,
                            footer: Row(
                              children: [
                                if (widget.detection != null &&
                                    widget.detection!.installed) ...[
                                  Icon(
                                    PolyglotIcons.check,
                                    size: 13,
                                    color: colors.statusOk,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'agy ${widget.detection!.version ?? ''} · '
                                    '${widget.detection!.authStatus == AgentAuthStatus.signedIn ? 'Signed in' : 'Installed'}',
                                    style: PolyglotTypography.uiLabel(
                                      colors.statusOk,
                                      size: 11.5,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                    ),
                                    child: Text(
                                      '·',
                                      style: PolyglotTypography.uiLabel(
                                        colors.textMuted,
                                        size: 11.5,
                                      ),
                                    ),
                                  ),
                                ],
                                Expanded(
                                  child: Text(
                                    'Leave blank to auto-detect',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PolyglotTypography.uiLabel(
                                      colors.textMuted,
                                      size: 11.5,
                                      weight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                PolyglotChip(
                                  onTap: _checking ? null : _runRecheck,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  borderRadius: 6,
                                  backgroundColor: colors.bgSubtle,
                                  borderColor: colors.borderSubtle,
                                  child: Text(
                                    _checking ? 'Checking…' : 'Re-check',
                                    style: PolyglotTypography.uiLabel(
                                      colors.textSecondary,
                                      size: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          _buildPathSection(
                            colors,
                            label: 'Default workspace',
                            controller: _workspaceController,
                            focusNode: _workspaceFocusNode,
                            hintText: 'Choose a default project folder…',
                            onCommit: (val) =>
                                unawaited(_saveWorkspaceIfChanged(val)),
                            onBrowse: _browseWorkspace,
                            footer: Text(
                              'Selected automatically when starting a new session',
                              style: PolyglotTypography.uiLabel(
                                colors.textMuted,
                                size: 11.5,
                                weight: FontWeight.w400,
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            'Appearance & Aerospace Accent',
                            style: PolyglotTypography.uiLabel(
                              colors.textPrimary,
                              size: 13,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              _ThemeSegmentedControl(
                                value: settings.themePreference,
                                onChanged: (pref) => unawaited(
                                  widget.settingsService.setThemePreference(
                                    pref,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              for (var i = 0; i < AccentPreset.all.length; i++)
                                ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  _AccentSwatch(
                                    preset: AccentPreset.all[i],
                                    selected:
                                        settings.accentColorId ==
                                        AccentPreset.all[i].id,
                                    onTap: () => unawaited(
                                      widget.settingsService.setAccentColorId(
                                        AccentPreset.all[i].id,
                                      ),
                                    ),
                                  ),
                                ],
                            ],
                          ),
                          const SizedBox(height: 18),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Optional glow layer',
                                      style: PolyglotTypography.uiLabel(
                                        colors.textPrimary,
                                        size: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Subtle bloom on active telemetry icons',
                                      style: PolyglotTypography.uiLabel(
                                        colors.textMuted,
                                        size: 11.5,
                                        weight: FontWeight.w400,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    _SegmentedChoice<bool>(
                                      value: settings.glowEffectsEnabled,
                                      items: const [
                                        (true, 'On'),
                                        (false, 'Off'),
                                      ],
                                      onChanged: (enabled) => unawaited(
                                        widget.settingsService
                                            .setGlowEffectsEnabled(enabled),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'File icon pack',
                                      style: PolyglotTypography.uiLabel(
                                        colors.textPrimary,
                                        size: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Pluggable SVG icons for diffs and changes',
                                      style: PolyglotTypography.uiLabel(
                                        colors.textMuted,
                                        size: 11.5,
                                        weight: FontWeight.w400,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    _SegmentedChoice<String>(
                                      value: settings.fileIconThemeId,
                                      items: [
                                        for (final pack
                                            in FileIconPackDescriptor.all)
                                          (pack.id, pack.name),
                                      ],
                                      onChanged: (id) => unawaited(
                                        widget.settingsService
                                            .setFileIconThemeId(id),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPathSection(
    PolyglotColors colors, {
    required String label,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hintText,
    required ValueChanged<String> onCommit,
    required VoidCallback onBrowse,
    required Widget footer,
  }) {
    final radius = BorderRadius.circular(8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: PolyglotTypography.uiLabel(colors.textPrimary, size: 13),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 38,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.bgElevated,
                        borderRadius: radius,
                        border: Border.all(color: colors.borderSubtle),
                      ),
                    ),
                    IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: focusNode.hasFocus ? 1.0 : 0.0,
                        duration: PolyglotMotion.fast(context),
                        curve: PolyglotMotion.easeOut,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            border: Border.all(
                              color: colors.accentPrimary.withValues(
                                alpha: 0.65,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: TextField(
                          controller: controller,
                          focusNode: focusNode,
                          onSubmitted: onCommit,
                          onTapOutside: (_) {
                            focusNode.unfocus();
                            onCommit(controller.text);
                          },
                          style: PolyglotTypography.mono(
                            colors.textPrimary,
                            size: 12,
                            height: 1.3,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                            hintText: hintText,
                            hintStyle: PolyglotTypography.mono(
                              colors.textMuted,
                              size: 12,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              PolyglotChip(
                onTap: onBrowse,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                borderRadius: 8,
                backgroundColor: colors.bgSubtle,
                borderColor: colors.borderStrong,
                child: Center(
                  child: Text(
                    'Browse…',
                    style: PolyglotTypography.uiLabel(
                      colors.textPrimary,
                      size: 12,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        footer,
      ],
    );
  }
}

final class _ThemeSegmentedControl extends StatelessWidget {
  const _ThemeSegmentedControl({required this.value, required this.onChanged});

  final ThemePreference value;
  final ValueChanged<ThemePreference> onChanged;

  @override
  Widget build(BuildContext context) {
    return _SegmentedChoice<ThemePreference>(
      value: value,
      items: const [
        (ThemePreference.system, 'System'),
        (ThemePreference.light, 'Light'),
        (ThemePreference.dark, 'Dark'),
      ],
      onChanged: onChanged,
    );
  }
}

final class _SegmentedChoice<T> extends StatelessWidget {
  const _SegmentedChoice({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (itemValue, label) in items)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(itemValue),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: value == itemValue
                        ? colors.bgElevated
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: value == itemValue
                        ? Border.all(color: colors.borderSubtle)
                        : null,
                  ),
                  child: Text(
                    label,
                    style: PolyglotTypography.uiLabel(
                      value == itemValue
                          ? colors.textPrimary
                          : colors.textSecondary,
                      size: 12,
                      weight: value == itemValue
                          ? FontWeight.w500
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

final class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AccentPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fill = context.isDark ? preset.darkColor : preset.lightColor;
    return Tooltip(
      message: '${preset.name} — ${preset.reference}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? colors.accentPrimary : Colors.transparent,
                width: 1.6,
              ),
            ),
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
            ),
          ),
        ),
      ),
    );
  }
}
