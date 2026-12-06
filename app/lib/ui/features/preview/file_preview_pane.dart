import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../infra/desktop_window.dart';
import '../../../infra/file_preview_loader.dart';
import '../../../services/app_settings.dart';
import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import 'default_preview_plugins.dart';
import 'plugins/code_diff_preview_plugin.dart';
import 'preview_plugin.dart';

/// Host container for Polyglot's **Preview Plugin Hub** inside the Right
/// Context Panel (`ContextPanelTab.preview`).
///
/// Loads any [FilePreviewRequest], resolves all matching [FilePreviewPlugin]s
/// from [PreviewPluginRegistry], renders an automatic multi-plugin switcher
/// whenever >1 preset matches (e.g. `Rendered | Code & Diff`, `Visual | Code & Diff`),
/// and wires `Copy`, configured External Editor launch (`VS Code`/`Cursor`/`Zed`),
/// and `Reveal`.
final class FilePreviewPane extends StatefulWidget {
  const FilePreviewPane({
    super.key,
    required this.request,
    required this.onOpenFileLink,
    required this.onOpenImageLightbox,
    this.settings,
    this.registry,
  });

  final FilePreviewRequest? request;
  final ValueChanged<FileLinkTarget> onOpenFileLink;
  final void Function(String pathOrUrl, {Uint8List? bytes, String? displayName})
  onOpenImageLightbox;
  final AppSettings? settings;
  final PreviewPluginRegistry? registry;

  @override
  State<FilePreviewPane> createState() => _FilePreviewPaneState();
}

final class _FilePreviewPaneState extends State<FilePreviewPane> {
  FilePreviewPayload? _payload;
  String? _loadedPath;
  bool _loading = false;
  String? _selectedPluginId;
  bool _dirty = false;
  bool _copied = false;
  int _loadEpoch = 0;

  PreviewPluginRegistry get _registry =>
      widget.registry ?? DefaultPreviewPlugins.instance;

  @override
  void initState() {
    super.initState();
    _selectedPluginId = widget.request?.preferredPluginId;
    unawaited(_loadCurrent(fromInit: true));
  }

  @override
  void didUpdateWidget(covariant FilePreviewPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final a = oldWidget.request;
    final b = widget.request;
    final pathChanged = a?.path != b?.path;
    final payloadInputChanged =
        pathChanged ||
        a?.inlineText != b?.inlineText ||
        a?.diffOldText != b?.diffOldText ||
        a?.inlineBytes != b?.inlineBytes ||
        a?.mimeType != b?.mimeType;
    if (payloadInputChanged || a?.preferredPluginId != b?.preferredPluginId) {
      _selectedPluginId = b?.preferredPluginId;
      if (pathChanged) {
        _payload = null;
        _loadedPath = null;
        _dirty = false;
      } else if (payloadInputChanged) {
        _dirty = false;
      }
      if (payloadInputChanged) {
        unawaited(_loadCurrent());
      }
    } else if (b?.startLine != null &&
        b!.startLine! > 0 &&
        (a?.startLine != b.startLine || a?.endLine != b.endLine) &&
        b.preferredPluginId == null) {
      _selectedPluginId = null;
    }
  }

  Future<void> _loadCurrent({bool fromInit = false}) async {
    final req = widget.request;
    if (req == null) {
      if (fromInit) {
        _payload = null;
        _loadedPath = null;
        _loading = false;
        _dirty = false;
      } else if (mounted) {
        setState(() {
          _payload = null;
          _loadedPath = null;
          _loading = false;
          _dirty = false;
        });
      }
      return;
    }
    final epoch = ++_loadEpoch;
    if (fromInit) {
      _loading = true;
      if (_loadedPath != req.path) {
        _payload = null;
        _loadedPath = null;
      }
    } else {
      setState(() {
        _loading = true;
        if (_loadedPath != req.path) {
          _payload = null;
          _loadedPath = null;
        }
      });
    }
    final payload = await FilePreviewLoader.load(
      req.path,
      workspacePath: req.workspacePath,
      inlineTextOverride: req.inlineText,
      diffOldTextOverride: req.diffOldText,
      inlineBytesOverride: req.inlineBytes,
      mimeTypeOverride: req.mimeType,
    );
    if (!mounted || epoch != _loadEpoch) return;
    setState(() {
      _payload = payload;
      _loadedPath = req.path;
      _loading = false;
    });
  }

  Future<void> _copyContent() async {
    final text = _payload?.text ?? widget.request?.path;
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final req = widget.request;
    if (req == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PolyglotIcons.file, size: 22, color: colors.textMuted),
              const SizedBox(height: 10),
              Text(
                'No file open in Preview.',
                style: PolyglotTypography.uiLabel(
                  colors.textSecondary,
                  size: 12.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Click any file:// link, Changes row, or attachment to inspect it side-by-side.',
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

    if (_loading && (_payload == null || _loadedPath != req.path)) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: colors.accentPrimary,
          ),
        ),
      );
    }

    final payload = _loadedPath == req.path ? _payload : null;
    if (payload == null) return const SizedBox.shrink();

    final desc = payload.descriptor;
    final preferredId =
        _selectedPluginId ??
        req.preferredPluginId ??
        (desc.isMarkdown
            ? (req.startLine != null && req.startLine! > 0
                  ? CodeDiffPreviewPlugin.pluginId
                  : widget.settings?.defaultMarkdownPreviewPluginId)
            : null);
    final matchedPlugins = _registry.resolvePlugins(
      desc,
      preferredPluginId: preferredId,
    );
    final activePlugin = matchedPlugins.isNotEmpty
        ? matchedPlugins.first
        : null;
    final showDirtyDot = _dirty && (activePlugin?.supportsEdit ?? false);

    final relDir = _relativeDirLabel(req.path, req.workspacePath);
    final lineRangeLabel = req.lineRangeLabel;
    final editorLabel = widget.settings?.externalEditorLabel ?? 'VS Code';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // File header + multi-plugin switcher + external actions
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PolyglotFileIcon(filePath: req.path, size: 15),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            desc.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PolyglotTypography.monoBadge(
                              colors.textPrimary,
                              size: 12,
                            ),
                          ),
                        ),
                        if (showDirtyDot) ...[
                          const SizedBox(width: 6),
                          StatusDot(color: colors.accentPrimary, size: 6),
                        ],
                      ],
                    ),
                  ),
                  if (lineRangeLabel != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.bgAccentSubtle,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        lineRangeLabel,
                        style: PolyglotTypography.monoBadge(
                          colors.accentPrimary,
                          size: 10.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 360;
                  final Widget? pluginSwitcher = matchedPlugins.length > 1
                      ? Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: colors.bgCanvas,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: colors.borderSubtle.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final plugin in matchedPlugins)
                                _PluginTabChip(
                                  label: plugin.displayName,
                                  selected: plugin.id == activePlugin?.id,
                                  onTap: () {
                                    if (plugin.id == activePlugin?.id) return;
                                    setState(() {
                                      _selectedPluginId = plugin.id;
                                      _dirty = false;
                                    });
                                  },
                                ),
                            ],
                          ),
                        )
                      : null;

                  final actionsRow = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PolyglotIconButton(
                        icon: _copied
                            ? PolyglotIcons.check
                            : PolyglotIcons.copy,
                        tooltip: _copied ? 'Copied' : 'Copy contents',
                        size: 13,
                        padding: const EdgeInsets.all(4),
                        color: _copied ? colors.statusOk : null,
                        onPressed: _copyContent,
                      ),
                      if (compact)
                        PolyglotIconButton(
                          icon: PolyglotIcons.openInNew,
                          tooltip: 'Open in $editorLabel',
                          size: 13,
                          padding: const EdgeInsets.all(4),
                          onPressed: () => unawaited(
                            DesktopWindow.openInExternalEditor(
                              req.path,
                              workspacePath: req.workspacePath,
                              line: req.startLine,
                              settings: widget.settings,
                            ),
                          ),
                        )
                      else
                        PolyglotChip(
                          onTap: () => unawaited(
                            DesktopWindow.openInExternalEditor(
                              req.path,
                              workspacePath: req.workspacePath,
                              line: req.startLine,
                              settings: widget.settings,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          borderRadius: 5,
                          backgroundColor: colors.bgHover,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                PolyglotIcons.openInNew,
                                size: 11,
                                color: colors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                editorLabel,
                                style: PolyglotTypography.uiLabel(
                                  colors.textSecondary,
                                  size: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(width: 2),
                      PolyglotIconButton(
                        icon: PolyglotIcons.folderOpen,
                        tooltip: 'Reveal in folder',
                        size: 13,
                        padding: const EdgeInsets.all(4),
                        onPressed: () => unawaited(
                          DesktopWindow.revealInFileManager(
                            req.path,
                            workspacePath: req.workspacePath,
                          ),
                        ),
                      ),
                    ],
                  );

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (relDir != null) ...[
                          Text(
                            relDir,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PolyglotTypography.mono(
                              colors.textMuted,
                              size: 10.5,
                            ),
                          ),
                          const SizedBox(height: 5),
                        ],
                        SizedBox(
                          width: constraints.maxWidth,
                          child: Wrap(
                            alignment: pluginSwitcher != null
                                ? WrapAlignment.spaceBetween
                                : WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ?pluginSwitcher,
                              actionsRow,
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      if (relDir != null)
                        Expanded(
                          child: Text(
                            relDir,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PolyglotTypography.mono(
                              colors.textMuted,
                              size: 10.5,
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      if (pluginSwitcher != null) ...[
                        const SizedBox(width: 6),
                        pluginSwitcher,
                      ],
                      const SizedBox(width: 6),
                      actionsRow,
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: colors.borderSubtle.withValues(alpha: 0.35),
        ),
        // Active plugin body
        Expanded(
          child: payload.error != null
              ? _buildErrorState(colors, payload.error!, req)
              : (activePlugin != null
                    ? activePlugin.buildView(
                        context,
                        PreviewPluginContext(
                          request: req,
                          payload: payload,
                          showDiffMode: req.initialDiffMode,
                          onOpenFileLink: (rawLink) {
                            final parsed = FileLinkTarget.parse(
                              rawLink,
                              workspacePath: req.workspacePath,
                            );
                            if (parsed != null) widget.onOpenFileLink(parsed);
                          },
                          onOpenImageLightbox: widget.onOpenImageLightbox,
                          onDirtyChanged: (dirty) {
                            if (mounted && _dirty != dirty) {
                              setState(() => _dirty = dirty);
                            }
                          },
                          onSaved: (savedText) {
                            if (!mounted) return;
                            setState(() {
                              _payload = FilePreviewPayload(
                                descriptor: payload.descriptor,
                                text: savedText,
                                bytes: payload.bytes,
                                diffBaselineText: payload.diffBaselineText,
                                diffBaselineLabel: payload.diffBaselineLabel,
                                lineCount: savedText.isEmpty
                                    ? 0
                                    : '\n'.allMatches(savedText).length + 1,
                              );
                            });
                          },
                        ),
                      )
                    : _buildErrorState(
                        colors,
                        'No preview plugin registered for ${desc.mimeType}.',
                        req,
                      )),
        ),
        // Calm metadata footer bar
        Divider(
          height: 1,
          thickness: 1,
          color: colors.borderSubtle.withValues(alpha: 0.35),
        ),
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          color: colors.bgSubtle,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  _leftStatusText(payload),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PolyglotTypography.mono(colors.textMuted, size: 10.5),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${payload.formattedSize}'
                  '${activePlugin != null ? ' · ${activePlugin.displayName}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: PolyglotTypography.mono(colors.textMuted, size: 10.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _leftStatusText(FilePreviewPayload payload) {
    final ext = payload.descriptor.extension.toUpperCase();
    final kind = ext.isNotEmpty ? ext : payload.descriptor.mimeType;
    if (payload.lineCount > 0) {
      return '$kind · UTF-8 · ${payload.lineCount} lines';
    }
    if (ext.isEmpty) {
      return payload.descriptor.mimeType;
    }
    return '$kind · ${payload.descriptor.mimeType}';
  }

  String? _relativeDirLabel(String filePath, String? workspacePath) {
    final dir = p.dirname(filePath);
    if (workspacePath != null && workspacePath.isNotEmpty) {
      final rel = p.relative(dir, from: workspacePath);
      if (!rel.startsWith('..')) {
        final posix = rel.replaceAll('\\', '/');
        return posix == '.' ? './' : '$posix/';
      }
    }
    return '${dir.replaceAll('\\', '/')}/';
  }

  Widget _buildErrorState(
    PolyglotColors colors,
    String message,
    FilePreviewRequest req,
  ) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PolyglotIcons.file, size: 22, color: colors.textMuted),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: PolyglotTypography.uiLabel(
              colors.textSecondary,
              size: 12,
              weight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 12),
          PolyglotChip(
            onTap: () => unawaited(
              DesktopWindow.openInExternalEditor(
                req.path,
                workspacePath: req.workspacePath,
                line: req.startLine,
                settings: widget.settings,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            borderRadius: 6,
            backgroundColor: colors.bgHover,
            child: Text(
              'Open externally',
              style: PolyglotTypography.uiLabel(colors.accentPrimary, size: 11.5),
            ),
          ),
        ],
      ),
    ),
  );
}

final class _PluginTabChip extends StatelessWidget {
  const _PluginTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? colors.bgAccentSubtle : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: PolyglotTypography.uiLabel(
              selected ? colors.accentPrimary : colors.textMuted,
              size: 10.5,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
