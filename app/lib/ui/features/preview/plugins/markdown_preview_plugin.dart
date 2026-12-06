import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../../infra/file_preview_loader.dart';
import '../../../design/polyglot_icons.dart';
import '../../../design/polyglot_theme.dart';
import '../../transcript/markdown_view.dart';
import '../preview_plugin.dart';

/// Rich Markdown preview plugin sharing Polyglot's unified
/// [PolyglotMarkdownView] engine (GFM, LaTeX, 28 Mermaid diagram types, HTML,
/// syntax-highlighted code fences, and clickable workspace links).
///
/// Because `.md` files also match [CodeDiffPreviewPlugin] (priority 50), the
/// Preview Plugin Hub automatically offers `Markdown | Code & Diff` switching.
final class MarkdownPreviewPlugin extends FilePreviewPlugin {
  const MarkdownPreviewPlugin();

  static const String pluginId = 'markdown';

  @override
  String get id => pluginId;

  @override
  String get displayName => 'Rendered';

  @override
  IconData get icon => PolyglotIcons.plan;

  @override
  int matchPriority(FilePreviewDescriptor file) {
    if (file.isBinary) return 0;
    return file.isMarkdown ? 100 : 0;
  }

  @override
  Widget buildView(BuildContext context, PreviewPluginContext pluginContext) {
    final colors = context.colors;
    final text = pluginContext.payload.text ?? '';
    final docDir = p.dirname(pluginContext.request.path);

    if (text.trim().isEmpty) {
      return Center(
        child: Text(
          'Empty Markdown document.',
          style: PolyglotTypography.uiLabel(colors.textMuted, size: 12),
        ),
      );
    }

    return ColoredBox(
      color: colors.bgCanvas,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        child: PolyglotMarkdownView(
          data: text,
          workspacePath: pluginContext.request.workspacePath ?? docDir,
          onOpenFileLink: (target) {
            final lineFrag = target.startLine != null
                ? '#L${target.startLine}'
                    '${target.endLine != null && target.endLine != target.startLine ? '-L${target.endLine}' : ''}'
                : '';
            pluginContext.onOpenFileLink('${target.path}$lineFrag');
          },
          onOpenImage: (urlOrPath) =>
              pluginContext.onOpenImageLightbox(urlOrPath),
        ),
      ),
    );
  }
}
