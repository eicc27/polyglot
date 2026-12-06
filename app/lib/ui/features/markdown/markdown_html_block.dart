import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import 'markdown_code_card.dart';

/// Safe HTML block renderer backed by `flutter_widget_from_html_core`.
///
/// Used both for embedded HTML blocks inside Markdown documents (e.g.
/// `<details>`, `<summary>`, `<table>`, styled `<div>`) and for fenced `html`
/// blocks with an optional `Preview | Source` toggle.
final class MarkdownHtmlBlock extends StatefulWidget {
  const MarkdownHtmlBlock({
    super.key,
    required this.html,
    this.initiallyRendered = true,
    this.showCardChrome = false,
    this.onTapUrl,
  });

  final String html;
  final bool initiallyRendered;
  final bool showCardChrome;
  final Future<bool> Function(String url)? onTapUrl;

  @override
  State<MarkdownHtmlBlock> createState() => _MarkdownHtmlBlockState();
}

final class _MarkdownHtmlBlockState extends State<MarkdownHtmlBlock> {
  late bool _rendered;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _rendered = widget.initiallyRendered;
  }

  Future<void> _copyHtml() async {
    await Clipboard.setData(ClipboardData(text: widget.html));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  Widget _buildHtmlWidget(PolyglotColors colors) => HtmlWidget(
    widget.html,
    textStyle: PolyglotTypography.body(colors.textPrimary, size: 13.5),
    onTapUrl: widget.onTapUrl,
    customStylesBuilder: (element) {
      switch (element.localName) {
        case 'a':
          return <String, String>{
            'color': _toCssHex(colors.accentPrimary),
            'text-decoration': 'underline',
          };
        case 'code':
        case 'kbd':
          return <String, String>{
            'font-family': 'JetBrainsMono',
            'background-color': _toCssHex(colors.bgSubtle),
            'padding': '1px 5px',
            'border-radius': '4px',
          };
        case 'th':
          return <String, String>{
            'background-color': _toCssHex(colors.bgSubtle),
            'padding': '6px 10px',
            'font-weight': '600',
          };
        case 'td':
          return <String, String>{'padding': '6px 10px'};
      }
      return null;
    },
  );

  static String _toCssHex(Color color) {
    final argb = color.toARGB32();
    final rgb = argb & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (!widget.showCardChrome) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: _buildHtmlWidget(colors),
      );
    }

    if (!_rendered) {
      return MarkdownCodeCard(
        language: 'html',
        code: widget.html,
        trailingActions: [
          PolyglotChip(
            onTap: () => setState(() => _rendered = true),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            borderRadius: 6,
            backgroundColor: colors.bgAccentSubtle,
            child: Text(
              'Preview',
              style: PolyglotTypography.uiLabel(colors.accentPrimary, size: 11),
            ),
          ),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'HTML PREVIEW',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PolyglotTypography.monoBadge(
                      colors.textMuted,
                      size: 10.5,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PolyglotChip(
                  onTap: () => setState(() => _rendered = false),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  borderRadius: 6,
                  backgroundColor: colors.bgHover,
                  child: Text(
                    'Source',
                    style: PolyglotTypography.uiLabel(
                      colors.textSecondary,
                      size: 11,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                PolyglotChip(
                  onTap: _copyHtml,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  borderRadius: 6,
                  backgroundColor: colors.bgHover,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _copied ? PolyglotIcons.check : PolyglotIcons.copy,
                        size: 12,
                        color: _copied ? colors.statusOk : colors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _copied ? 'Copied' : 'Copy',
                        style: PolyglotTypography.uiLabel(
                          _copied ? colors.statusOk : colors.textSecondary,
                          size: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.borderSubtle),
          Padding(
            padding: const EdgeInsets.all(14),
            child: _buildHtmlWidget(colors),
          ),
        ],
      ),
    );
  }
}
