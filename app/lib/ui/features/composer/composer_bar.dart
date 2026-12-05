import 'dart:io';

import 'package:acp/acp.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../services/workspace_service.dart';
import '../../design/aerospace_icons.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';

/// Aerospace Composer supporting both prominent Hero (empty state) and
/// single-surface integrated borderless Docked (active transcript) presentations,
/// with safe CJK IME submission handling, animated lunar reasoning effort,
/// semantic approval-level / Plan workflow selection, and orbital context ring.
final class ComposerBar extends StatefulWidget {
  const ComposerBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.heroMode,
    required this.agentName,
    required this.isAgentReady,
    required this.isBusy,
    required this.workspacePath,
    required this.recentWorkspaces,
    required this.onSubmit,
    required this.onStop,
    this.onSelectWorkspace,
    this.modelLabel,
    this.modelConfigOption,
    this.legacyModels,
    this.onSelectModel,
    this.thoughtLevelConfigOption,
    this.onSelectThoughtLevel,
    this.modeLabel,
    this.currentModeId,
    this.availableModes = const [],
    this.onSelectMode,
    this.contextUsed = 0,
    this.contextSize = 0,
    this.hasPendingPermission = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool heroMode;
  final String agentName;
  final bool isAgentReady;
  final bool isBusy;
  final String? workspacePath;
  final List<WorkspaceEntry> recentWorkspaces;

  /// Null when in an active session whose workspace `cwd` is fixed.
  final ValueChanged<String>? onSelectWorkspace;
  final ValueChanged<String> onSubmit;
  final VoidCallback onStop;
  final String? modelLabel;
  final ConfigOption? modelConfigOption;
  final SessionModels? legacyModels;
  final ValueChanged<String>? onSelectModel;
  final ConfigOption? thoughtLevelConfigOption;
  final ValueChanged<String>? onSelectThoughtLevel;
  final String? modeLabel;
  final String? currentModeId;
  final List<ModeInfo> availableModes;
  final ValueChanged<String>? onSelectMode;
  final int contextUsed;
  final int contextSize;
  final bool hasPendingPermission;

  @override
  State<ComposerBar> createState() => _ComposerBarState();
}

final class _ComposerBarState extends State<ComposerBar> {
  final GlobalKey _workspaceKey = GlobalKey();
  final GlobalKey _modelKey = GlobalKey();
  final GlobalKey _thoughtKey = GlobalKey();
  final GlobalKey _modeKey = GlobalKey();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(covariant ComposerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted && _focused != widget.focusNode.hasFocus) {
      setState(() => _focused = widget.focusNode.hasFocus);
    }
  }

  void _onTextChange() {
    if (mounted) setState(() {});
  }

  void _submitIfReady() {
    if (widget.isBusy) return;
    final text = widget.controller.text.trim();
    if (text.isEmpty) return;
    widget.controller.clear();
    widget.onSubmit(text);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter) return KeyEventResult.ignored;

    // CJK IME safety: if an IME composition range is active, let Enter commit
    // the candidate text instead of submitting the prompt.
    final composing = widget.controller.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }

    // Let Ctrl+Enter / Cmd+Enter bubble up for M2 workspace permission approval.
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final isShift = HardwareKeyboard.instance.isShiftPressed;
    if (isShift) {
      return KeyEventResult.ignored; // Insert newline naturally
    }

    // When an approval prompt is pending and the composer draft is empty, let
    // bare Enter bubble up to approve once (safe against accidental send).
    if (widget.hasPendingPermission && widget.controller.text.trim().isEmpty) {
      return KeyEventResult.ignored;
    }

    _submitIfReady();
    return KeyEventResult.handled;
  }

  Future<void> _showWorkspaceMenu() async {
    final onSelect = widget.onSelectWorkspace;
    if (onSelect == null) return;
    final renderBox =
        _workspaceKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final colors = context.colors;
    final rows = <Widget>[];
    if (widget.recentWorkspaces.isNotEmpty) {
      rows.add(const _MenuSectionHeader(label: 'RECENT WORKSPACES'));
      for (final ws in widget.recentWorkspaces) {
        final isSelected = _samePath(ws.path, widget.workspacePath);
        rows.add(
          _AnchoredMenuItem(
            selected: isSelected,
            onTap: () => Navigator.of(context).pop<String>(ws.path),
            child: Row(
              children: [
                Icon(
                  PolyglotIcons.folder,
                  size: 14,
                  color: isSelected
                      ? colors.accentPrimary
                      : colors.accentSecondary,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ws.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.uiLabel(
                          colors.textPrimary,
                          size: 12.5,
                          weight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      Text(
                        ws.path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.mono(
                          colors.textMuted,
                          size: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      PolyglotIcons.check,
                      size: 14,
                      color: colors.accentPrimary,
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Divider(
            height: 1,
            thickness: 1,
            color: colors.borderSubtle.withValues(alpha: 0.45),
          ),
        ),
      );
    }

    rows.add(
      _AnchoredMenuItem(
        onTap: () => Navigator.of(context).pop<String>('__browse__'),
        child: Row(
          children: [
            Icon(
              PolyglotIcons.newSession,
              size: 14,
              color: colors.textSecondary,
            ),
            const SizedBox(width: 9),
            Text(
              'Open another folder…',
              style: PolyglotTypography.uiLabel(colors.textPrimary, size: 12.5),
            ),
          ],
        ),
      ),
    );

    final selected = await _showAnchoredMenu<String>(
      context: context,
      triggerBox: renderBox,
      preferAbove: !widget.heroMode,
      minWidth: 288,
      maxWidth: 348,
      children: rows,
    );

    if (selected == null || !mounted) return;
    if (selected == '__browse__') {
      final chosen = await getDirectoryPath(
        initialDirectory: widget.workspacePath,
        confirmButtonText: 'Select Workspace',
      );
      if (chosen != null && chosen.trim().isNotEmpty) {
        onSelect(chosen);
      }
      return;
    }
    onSelect(selected);
  }

  /// Pure Model Picker — single source of truth for model selection (reasoning
  /// effort lives exclusively in the dedicated moon-phase trigger).
  Future<void> _showModelMenu() async {
    final onSelect = widget.onSelectModel;
    final options = _availableModelChoices();
    if (onSelect == null || options.isEmpty) return;

    final renderBox =
        _modelKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final colors = context.colors;

    final selected = await _showAnchoredMenu<String>(
      context: context,
      triggerBox: renderBox,
      preferAbove: !widget.heroMode,
      minWidth: 260,
      maxWidth: 330,
      children: [
        _MenuSectionHeader(
          label: 'MODEL · ${widget.agentName.toUpperCase()}',
          trailing: '${options.length} available',
        ),
        for (final (id, name, desc, isCurrent) in options)
          _AnchoredMenuItem(
            selected: isCurrent,
            onTap: () => Navigator.of(context).pop<String>(id),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.uiLabel(
                          colors.textPrimary,
                          size: 12.5,
                          weight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      if (desc != null && desc.isNotEmpty)
                        Text(
                          desc,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PolyglotTypography.monoBadge(
                            colors.textMuted,
                            size: 10,
                            weight: FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
                if (isCurrent)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      PolyglotIcons.check,
                      size: 14,
                      color: colors.accentPrimary,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );

    if (selected != null) {
      onSelect(selected);
    }
  }

  /// Dynamic N-level Reasoning Effort popover with programmatic true silver
  /// moon phases (supports 2, 3, 4, 5, 6+ levels seamlessly).
  Future<void> _showThoughtLevelMenu() async {
    final opt = widget.thoughtLevelConfigOption;
    final onSelect = widget.onSelectThoughtLevel;
    if (opt == null || opt.options.isEmpty || onSelect == null) return;

    final renderBox =
        _thoughtKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final colors = context.colors;

    final selected = await _showAnchoredMenu<String>(
      context: context,
      triggerBox: renderBox,
      preferAbove: !widget.heroMode,
      minWidth: 218,
      maxWidth: 270,
      children: [
        _MenuSectionHeader(
          label: 'REASONING EFFORT',
          trailing: '${opt.options.length} levels',
        ),
        for (final choice in opt.options)
          _AnchoredMenuItem(
            selected: choice.value == opt.currentValue,
            onTap: () => Navigator.of(context).pop<String>(choice.value),
            child: Row(
              children: [
                LunarPhaseIcon(
                  phase: lunarPhaseForOption(opt.options, choice.value),
                  size: 15,
                  glowActive: choice.value == opt.currentValue,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        choice.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.uiLabel(
                          colors.textPrimary,
                          size: 12.5,
                          weight: choice.value == opt.currentValue
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (choice.description != null &&
                          choice.description!.isNotEmpty)
                        Text(
                          choice.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PolyglotTypography.uiLabel(
                            colors.textMuted,
                            size: 10.5,
                            weight: FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
                if (choice.value == opt.currentValue)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      PolyglotIcons.check,
                      size: 14,
                      color: colors.accentPrimary,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );

    if (selected != null) {
      onSelect(selected);
    }
  }

  /// Semantically split Approval Level (`Default` / `Accept edits` / `Auto`)
  /// vs. Workflow (`Plan`) popover matching the real distinction between
  /// permission autonomy and read-only planning.
  Future<void> _showModeMenu() async {
    final onSelect = widget.onSelectMode;
    final modes = widget.availableModes;
    if (onSelect == null || modes.isEmpty) return;

    final renderBox = _modeKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final colors = context.colors;

    final approvalModes = <ModeInfo>[];
    final workflowModes = <ModeInfo>[];
    for (final mode in modes) {
      if (approvalModeKindForId(mode.id) == ApprovalModeKind.plan) {
        workflowModes.add(mode);
      } else {
        approvalModes.add(mode);
      }
    }

    Widget buildModeRow(ModeInfo mode) {
      final isSelected = mode.id == widget.currentModeId;
      final kind = approvalModeKindForId(mode.id);
      final iconColor = isSelected
          ? colors.accentPrimary
          : (kind == ApprovalModeKind.plan
                ? colors.accentSecondary
                : colors.textSecondary);
      return _AnchoredMenuItem(
        selected: isSelected,
        onTap: () => Navigator.of(context).pop<String>(mode.id),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: AnimatedApprovalModeIcon(
                kind: kind,
                color: iconColor,
                size: 15,
                glowActive: isSelected,
                glowIntensity: 0.85,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    mode.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.uiLabel(
                      colors.textPrimary,
                      size: 12.5,
                      weight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (mode.description != null && mode.description!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        mode.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.uiLabel(
                          colors.textMuted,
                          size: 10.5,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (isSelected)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 2),
                child: Icon(
                  PolyglotIcons.check,
                  size: 14,
                  color: colors.accentPrimary,
                ),
              ),
          ],
        ),
      );
    }

    final selected = await _showAnchoredMenu<String>(
      context: context,
      triggerBox: renderBox,
      preferAbove: !widget.heroMode,
      minWidth: 278,
      maxWidth: 340,
      children: [
        if (approvalModes.isNotEmpty) ...[
          const _MenuSectionHeader(label: 'APPROVAL LEVEL'),
          for (final mode in approvalModes) buildModeRow(mode),
        ],
        if (approvalModes.isNotEmpty && workflowModes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
            child: Divider(
              height: 1,
              thickness: 1,
              color: colors.borderSubtle.withValues(alpha: 0.45),
            ),
          ),
        if (workflowModes.isNotEmpty) ...[
          const _MenuSectionHeader(label: 'WORKFLOW'),
          for (final mode in workflowModes) buildModeRow(mode),
        ],
      ],
    );

    if (selected != null) {
      onSelect(selected);
    }
  }

  List<(String id, String name, String? description, bool current)>
  _availableModelChoices() {
    final opt = widget.modelConfigOption;
    if (opt != null && opt.options.isNotEmpty) {
      return [
        for (final choice in opt.options)
          (
            choice.value,
            choice.name,
            choice.description,
            choice.value == opt.currentValue,
          ),
      ];
    }
    final legacy = widget.legacyModels;
    if (legacy != null && legacy.availableModels.isNotEmpty) {
      return [
        for (final model in legacy.availableModels)
          (
            model.modelId,
            model.name,
            model.description,
            model.modelId == legacy.currentModelId,
          ),
      ];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final canSend = widget.controller.text.trim().isNotEmpty && !widget.isBusy;
    final radius = BorderRadius.circular(widget.heroMode ? 16 : 14);

    final heroShadows = widget.heroMode
        ? (isDark
              ? [
                  BoxShadow(
                    color: colors.accentPrimary.withValues(alpha: 0.11),
                    blurRadius: 34,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.42),
                    offset: const Offset(0, 14),
                    blurRadius: 32,
                    spreadRadius: -8,
                  ),
                ]
              : [
                  BoxShadow(
                    color: const Color(0xFF403324).withValues(alpha: 0.09),
                    offset: const Offset(0, 12),
                    blurRadius: 30,
                    spreadRadius: -6,
                  ),
                  BoxShadow(
                    color: colors.accentPrimary.withValues(alpha: 0.05),
                    offset: const Offset(0, 2),
                    blurRadius: 10,
                  ),
                ])
        : const <BoxShadow>[];

    final hasThoughtLevel =
        widget.thoughtLevelConfigOption != null &&
        widget.thoughtLevelConfigOption!.options.isNotEmpty;
    final hasModes = widget.availableModes.isNotEmpty;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.bgElevated,
              borderRadius: radius,
              border: Border.all(
                color: widget.heroMode
                    ? colors.borderStrong
                    : colors.borderSubtle.withValues(alpha: 0.65),
                width: widget.heroMode ? 1.15 : 1.0,
              ),
              boxShadow: heroShadows,
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _focused ? 1.0 : 0.0,
              duration: PolyglotMotion.fast(context),
              curve: PolyglotMotion.easeOut,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: colors.accentPrimary.withValues(
                      alpha: isDark ? 0.48 : 0.45,
                    ),
                    width: widget.heroMode ? 1.25 : 1.1,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: widget.heroMode
              ? const EdgeInsets.fromLTRB(18, 18, 18, 14)
              : const EdgeInsets.fromLTRB(14, 10, 10, 8),
          child: widget.heroMode
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTextField(colors, minLines: 2, maxLines: 7),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(child: _buildHeroAgentChip(colors)),
                              const SizedBox(width: 8),
                              Flexible(child: _buildHeroWorkspaceChip(colors)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Shift+Enter newline',
                          style: PolyglotTypography.monoBadge(
                            colors.textMuted,
                            size: 10.5,
                            weight: FontWeight.w400,
                          ),
                        ),
                        const SizedBox(width: 10),
                        _buildActionButton(colors, canSend: canSend),
                      ],
                    ),
                  ],
                )
              // Single-surface integrated borderless active composer:
              // textarea + action button on top, quiet borderless controls +
              // Orbital Context Ring integrated cleanly in the footer!
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: _buildTextField(
                              colors,
                              minLines: 1,
                              maxLines: 6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _buildActionButton(colors, canSend: canSend),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _buildInlineModelControl(colors),
                              if (hasThoughtLevel) ...[
                                _MicroDot(color: colors.textMuted),
                                _buildInlineEffortControl(colors),
                              ],
                              if (hasModes) ...[
                                _MicroDot(color: colors.textMuted),
                                _buildInlineModeControl(colors),
                              ],
                            ],
                          ),
                        ),
                        if (widget.contextSize > 0) ...[
                          const SizedBox(width: 10),
                          _buildContextRingMeter(colors),
                        ],
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildTextField(
    PolyglotColors colors, {
    required int minLines,
    required int maxLines,
  }) => Focus(
    onKeyEvent: _handleKeyEvent,
    child: TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      style: PolyglotTypography.body(
        colors.textPrimary,
        size: widget.heroMode ? 15 : 13.5,
      ),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: widget.hasPendingPermission
            ? 'Agent is awaiting permission…'
            : (widget.isBusy
                  ? 'Agent is responding…'
                  : (widget.heroMode
                        ? 'Describe a feature, inspect a repo, or start a conversation…'
                        : 'Follow up… (Shift+Enter for newline)')),
        hintStyle: PolyglotTypography.body(
          widget.heroMode ? colors.textSecondary : colors.textMuted,
          size: widget.heroMode ? 15 : 13.5,
        ),
      ),
    ),
  );

  /// Borderless quiet model selector inside active composer footer.
  Widget _buildInlineModelControl(PolyglotColors colors) {
    final hasModelChoices =
        widget.onSelectModel != null && _availableModelChoices().isNotEmpty;
    final display = (widget.modelLabel != null && widget.modelLabel!.isNotEmpty)
        ? widget.modelLabel!
        : widget.agentName;
    return _GhostInlineTrigger(
      key: _modelKey,
      onTap: hasModelChoices ? _showModelMenu : null,
      tooltip: '${widget.agentName} · $display',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 190),
            child: Text(
              display,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PolyglotTypography.uiLabel(
                colors.textSecondary,
                size: 11.5,
              ),
            ),
          ),
          if (hasModelChoices) ...[
            const SizedBox(width: 3),
            Icon(PolyglotIcons.chevronDown, size: 13, color: colors.textMuted),
          ],
        ],
      ),
    );
  }

  /// Borderless animated Moon-Phase reasoning effort trigger (true silver
  /// moonlight, smooth phase morph on level change).
  Widget _buildInlineEffortControl(PolyglotColors colors) {
    final opt = widget.thoughtLevelConfigOption!;
    final interactive = widget.onSelectThoughtLevel != null;
    final phase = lunarPhaseForOption(opt.options, opt.currentValue);
    return _GhostInlineTrigger(
      key: _thoughtKey,
      onTap: interactive ? _showThoughtLevelMenu : null,
      tooltip: '${opt.name}: ${opt.currentLabel} (${opt.options.length} levels)',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LunarPhaseIcon(
            phase: phase,
            size: 13.5,
            glowActive: phase > 0.02,
          ),
          const SizedBox(width: 5.5),
          Text(
            opt.currentLabel,
            style: PolyglotTypography.uiLabel(colors.textSecondary, size: 11.5),
          ),
          if (interactive) ...[
            const SizedBox(width: 3),
            Icon(PolyglotIcons.chevronDown, size: 13, color: colors.textMuted),
          ],
        ],
      ),
    );
  }

  /// Borderless animated Approval Level / Plan Workflow trigger.
  /// Visually transforms into a highlighted Plan Route pill when in Plan mode!
  Widget _buildInlineModeControl(PolyglotColors colors) {
    final interactive = widget.onSelectMode != null;
    final label = widget.modeLabel ?? widget.currentModeId ?? 'Default';
    final kind = approvalModeKindForId(widget.currentModeId);
    final isPlan = kind == ApprovalModeKind.plan;
    final isElevated =
        kind == ApprovalModeKind.auto || kind == ApprovalModeKind.acceptEdits;

    final fg = isPlan
        ? colors.accentPrimary
        : (isElevated ? colors.statusOk : colors.textSecondary);
    final iconColor = isPlan
        ? colors.accentPrimary
        : (isElevated ? colors.statusOk : colors.textMuted);

    return _GhostInlineTrigger(
      key: _modeKey,
      onTap: interactive ? _showModeMenu : null,
      tooltip: isPlan ? 'Workflow: $label' : 'Approval level: $label',
      restingBackground: isPlan
          ? colors.bgAccentSubtle
          : (isElevated ? colors.statusOkSubtle.withValues(alpha: 0.75) : null),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedApprovalModeIcon(
            kind: kind,
            color: iconColor,
            size: 13.5,
            glowActive: true,
            glowIntensity: isPlan ? 1.0 : (isElevated ? 0.92 : 0.65),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: PolyglotTypography.uiLabel(
              fg,
              size: 11.5,
              weight: isPlan ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          if (interactive) ...[
            const SizedBox(width: 3),
            Icon(
              PolyglotIcons.chevronDown,
              size: 13,
              color: isPlan ? colors.accentPrimary : colors.textMuted,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildContextRingMeter(PolyglotColors colors) {
    final fraction = widget.contextSize > 0
        ? (widget.contextUsed / widget.contextSize).clamp(0.0, 1.0)
        : 0.0;
    final pct = (fraction * 100).toStringAsFixed(fraction < 0.1 ? 1 : 0);
    final usedText = _formatTokenCount(widget.contextUsed);
    final totalText = _formatTokenCount(widget.contextSize);
    return Tooltip(
      message: 'Context: $usedText / $totalText ($pct%)',
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OrbitalContextRing(fraction: fraction, size: 13.5),
            const SizedBox(width: 6),
            Text(
              usedText,
              style: PolyglotTypography.monoBadge(
                colors.textMuted,
                size: 10.5,
                weight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroAgentChip(PolyglotColors colors) {
    final hasModelChoices =
        widget.onSelectModel != null && _availableModelChoices().isNotEmpty;
    final modelText = widget.modelLabel;
    return PolyglotChip(
      key: _modelKey,
      onTap: hasModelChoices ? _showModelMenu : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      borderRadius: 9,
      backgroundColor: colors.bgHover,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusDot(
            color: widget.isAgentReady ? colors.statusOk : colors.textMuted,
            size: 6,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              widget.agentName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PolyglotTypography.uiLabel(colors.textPrimary, size: 12.5),
            ),
          ),
          if (modelText != null && modelText.isNotEmpty) ...[
            Text(
              ' · ',
              style: PolyglotTypography.uiLabel(colors.textMuted, size: 12.5),
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  modelText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PolyglotTypography.uiLabel(
                    colors.textSecondary,
                    size: 12.5,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
            ),
          ],
          if (hasModelChoices) ...[
            const SizedBox(width: 4),
            Icon(PolyglotIcons.chevronDown, size: 14, color: colors.textMuted),
          ],
        ],
      ),
    );
  }

  Widget _buildHeroWorkspaceChip(PolyglotColors colors) {
    final ws = widget.workspacePath;
    final interactive = widget.onSelectWorkspace != null;
    final label = (ws != null && ws.isNotEmpty)
        ? (p.basename(p.normalize(ws)).isNotEmpty
              ? p.basename(p.normalize(ws))
              : ws)
        : 'Choose folder…';

    return PolyglotChip(
      key: _workspaceKey,
      onTap: interactive ? _showWorkspaceMenu : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      borderRadius: 9,
      backgroundColor: colors.bgHover,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PolyglotIcons.folder, size: 13.5, color: colors.accentSecondary),
          const SizedBox(width: 6),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PolyglotTypography.uiLabel(
                  colors.textPrimary,
                  size: 12.5,
                ),
              ),
            ),
          ),
          if (interactive) ...[
            const SizedBox(width: 3),
            Icon(PolyglotIcons.chevronDown, size: 14, color: colors.textMuted),
          ],
        ],
      ),
    );
  }

  Widget _buildActionButton(PolyglotColors colors, {required bool canSend}) {
    if (widget.isBusy) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onStop,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colors.bgHover,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PolyglotIcons.stop, size: 13, color: colors.statusDanger),
                const SizedBox(width: 5),
                Text(
                  'Stop',
                  style: PolyglotTypography.uiLabel(
                    colors.textPrimary,
                    size: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final radius = BorderRadius.circular(9);
    return MouseRegion(
      cursor: canSend ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: canSend ? _submitIfReady : null,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.bgHover,
                  borderRadius: radius,
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: canSend ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.accentPrimary,
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(7.5),
              child: Icon(
                PolyglotIcons.send,
                size: 15,
                color: canSend ? colors.accentOnPrimary : colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _samePath(String a, String? b) {
    if (b == null) return false;
    final na = p.normalize(a);
    final nb = p.normalize(b);
    return Platform.isWindows ? na.toLowerCase() == nb.toLowerCase() : na == nb;
  }

  static String _formatTokenCount(int count) {
    if (count >= 1000000) {
      final m = count / 1000000;
      return '${m == m.roundToDouble() ? m.toInt() : m.toStringAsFixed(1)}M';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return '$count';
  }
}

final class _MicroDot extends StatelessWidget {
  const _MicroDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Container(
      width: 2.5,
      height: 2.5,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.4),
        shape: BoxShape.circle,
      ),
    ),
  );
}

/// Borderless hoverable inline control inside the integrated composer footer.
final class _GhostInlineTrigger extends StatefulWidget {
  const _GhostInlineTrigger({
    super.key,
    required this.child,
    this.onTap,
    this.tooltip,
    this.restingBackground,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? restingBackground;

  @override
  State<_GhostInlineTrigger> createState() => _GhostInlineTriggerState();
}

final class _GhostInlineTriggerState extends State<_GhostInlineTrigger> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final interactive = widget.onTap != null;
    final radius = BorderRadius.circular(6);
    final trigger = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.restingBackground ?? Colors.transparent,
                  borderRadius: radius,
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: (_hovered && interactive) ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.bgHover,
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: widget.child,
            ),
          ],
        ),
      ),
    );
    if (widget.tooltip == null) return trigger;
    return Tooltip(message: widget.tooltip!, child: trigger);
  }
}

/// Shows an aerospace-styled border-diet popover anchored cleanly above or
/// below [triggerBox] with soft shadow elevation and calibrated entrance motion.
Future<T?> _showAnchoredMenu<T>({
  required BuildContext context,
  required RenderBox triggerBox,
  required bool preferAbove,
  required double minWidth,
  required double maxWidth,
  required List<Widget> children,
}) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final triggerTopLeft = triggerBox.localToGlobal(
    Offset.zero,
    ancestor: overlay,
  );
  final triggerRect = triggerTopLeft & triggerBox.size;
  final screenSize = overlay.size;
  const edgeMargin = 12.0;
  const gap = 8.0;

  final openAbove =
      preferAbove || (screenSize.height - triggerRect.bottom < 220);
  final left = triggerRect.left.clamp(
    edgeMargin,
    (screenSize.width - maxWidth - edgeMargin).clamp(
      edgeMargin,
      double.infinity,
    ),
  );
  final availableHeight = openAbove
      ? (triggerRect.top - gap - edgeMargin).clamp(120.0, 360.0)
      : (screenSize.height - triggerRect.bottom - gap - edgeMargin).clamp(
          120.0,
          360.0,
        );

  final duration = PolyglotMotion.fast(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss menu',
    barrierColor: Colors.transparent,
    transitionDuration: duration,
    pageBuilder: (dialogContext, _, _) {
      final colors = dialogContext.colors;
      final isDark = dialogContext.isDark;
      return Stack(
        children: [
          Positioned(
            left: left,
            top: openAbove ? null : triggerRect.bottom + gap,
            bottom: openAbove
                ? screenSize.height - triggerRect.top + gap
                : null,
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: minWidth,
                  maxWidth: maxWidth,
                  maxHeight: availableHeight,
                ),
                child: Container(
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
                        offset: Offset(0, openAbove ? -8 : 10),
                        blurRadius: 28,
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (dialogContext, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: PolyglotMotion.easeOut,
      );
      final slideStart = openAbove ? const Offset(0, 6) : const Offset(0, -6);
      return FadeTransition(
        opacity: curved,
        child: AnimatedBuilder(
          animation: curved,
          builder: (context, inner) {
            final dy = slideStart.dy * (1 - curved.value);
            return Transform.translate(offset: Offset(0, dy), child: inner);
          },
          child: child,
        ),
      );
    },
  );
}

final class _MenuSectionHeader extends StatelessWidget {
  const _MenuSectionHeader({required this.label, this.trailing});

  final String label;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
    child: Row(
      children: [
        Text(
          label,
          style: PolyglotTypography.mono(
            context.colors.textMuted,
            size: 10,
            weight: FontWeight.w500,
          ),
        ),
        if (trailing != null) ...[
          const Spacer(),
          Text(
            trailing!,
            style: PolyglotTypography.mono(
              context.colors.textMuted.withValues(alpha: 0.8),
              size: 10,
            ),
          ),
        ],
      ],
    ),
  );
}

final class _AnchoredMenuItem extends StatefulWidget {
  const _AnchoredMenuItem({
    required this.child,
    required this.onTap,
    this.selected = false,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool selected;

  @override
  State<_AnchoredMenuItem> createState() => _AnchoredMenuItemState();
}

final class _AnchoredMenuItemState extends State<_AnchoredMenuItem> {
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
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
