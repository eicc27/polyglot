import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../../../session/goal_format.dart';
import '../../design/glow_layer.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';

/// Document-style Markdown renderer tuned for Polyglot's Aerospace typography
/// (`Newsreader` headings, `Inter` prose, `JetBrainsMono` syntax-highlighted code).
final class PolyglotMarkdownView extends StatelessWidget {
  const PolyglotMarkdownView({
    super.key,
    required this.data,
    this.isStreaming = false,
  });

  final String data;
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    final sanitized = GoalPromptFormat.stripHtmlComments(
      data,
      hideTrailingPartialGoalMarker: isStreaming,
    );
    if (sanitized.trim().isEmpty) return const SizedBox.shrink();

    final document = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final nodes = document.parse(sanitized);
    if (nodes.isEmpty) return const SizedBox.shrink();

    final children = <Widget>[];
    for (var i = 0; i < nodes.length; i++) {
      final widget = _buildBlock(context, nodes[i]);
      if (widget != null) {
        if (children.isNotEmpty) {
          children.add(const SizedBox(height: 10));
        }
        children.add(widget);
      }
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget? _buildBlock(BuildContext context, md.Node node) {
    final colors = context.colors;
    if (node is md.Text) {
      final text = node.text.trim();
      if (text.isEmpty || (text.startsWith('<!--') && text.endsWith('-->'))) {
        return null;
      }
      return Text(text, style: PolyglotTypography.body(colors.textPrimary));
    }
    if (node is! md.Element) return null;

    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
        final size = switch (node.tag) {
          'h1' => 21.0,
          'h2' => 18.0,
          'h3' => 15.5,
          _ => 14.5,
        };
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(
            TextSpan(
              style: PolyglotTypography.heading(colors.textPrimary, size: size),
              children: _buildInlines(
                context,
                node.children,
                PolyglotTypography.heading(colors.textPrimary, size: size),
              ),
            ),
          ),
        );

      case 'p':
        final base = PolyglotTypography.body(colors.textPrimary);
        return Text.rich(
          TextSpan(
            style: base,
            children: _buildInlines(context, node.children, base),
          ),
        );

      case 'pre':
        final codeElem = (node.children ?? const <md.Node>[])
            .whereType<md.Element>()
            .firstWhere((el) => el.tag == 'code', orElse: () => node);
        final rawClass = codeElem.attributes['class'] ?? '';
        final lang = rawClass.startsWith('language-')
            ? rawClass.substring('language-'.length)
            : '';
        final codeText = codeElem.textContent.replaceFirst(RegExp(r'\n$'), '');
        return _CodeBlockCard(language: lang, code: codeText);

      case 'ul':
      case 'ol':
        final ordered = node.tag == 'ol';
        final items = (node.children ?? const <md.Node>[])
            .whereType<md.Element>()
            .where((el) => el.tag == 'li')
            .toList(growable: false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: ordered ? 20 : 19,
                      child: ordered
                          ? Text(
                              '${i + 1}.',
                              style: PolyglotTypography.body(
                                colors.accentSecondary,
                                size: 13.5,
                                weight: FontWeight.w500,
                              ),
                            )
                          : Padding(
                              padding: const EdgeInsets.only(left: 4, top: 8),
                              child: Align(
                                alignment: Alignment.topLeft,
                                child: PolyglotGlowLayer(
                                  color: colors.accentSecondary,
                                  style: PolyglotGlowStyle.pinpoint,
                                  radius: 5.5,
                                  darkOpacity: 0.28,
                                  lightOpacity: 0.16,
                                  child: Container(
                                    width: 4.5,
                                    height: 4.5,
                                    decoration: BoxDecoration(
                                      color: colors.accentSecondary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    Expanded(child: _buildListItem(context, items[i])),
                  ],
                ),
              ),
          ],
        );

      case 'blockquote':
        final inner = (node.children ?? const <md.Node>[])
            .map((child) => _buildBlock(context, child))
            .whereType<Widget>()
            .toList(growable: false);
        return Container(
          padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: colors.accentSecondary.withValues(alpha: 0.65),
                width: 2.5,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: inner,
          ),
        );

      case 'hr':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Divider(height: 1, thickness: 1, color: colors.borderSubtle),
        );

      case 'table':
        return _buildTable(context, node);

      default:
        final base = PolyglotTypography.body(colors.textPrimary);
        return Text.rich(
          TextSpan(
            style: base,
            children: _buildInlines(context, node.children, base),
          ),
        );
    }
  }

  Widget _buildListItem(BuildContext context, md.Element li) {
    final colors = context.colors;
    final children = li.children ?? const <md.Node>[];
    final hasBlockChild = children.any(
      (n) =>
          n is md.Element &&
          const {'p', 'pre', 'ul', 'ol', 'blockquote'}.contains(n.tag),
    );
    if (!hasBlockChild) {
      final base = PolyglotTypography.body(colors.textPrimary, size: 13.5);
      return Text.rich(
        TextSpan(style: base, children: _buildInlines(context, children, base)),
      );
    }
    final blocks = <Widget>[];
    for (final child in children) {
      final w = _buildBlock(context, child);
      if (w != null) {
        if (blocks.isNotEmpty) blocks.add(const SizedBox(height: 6));
        blocks.add(w);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: blocks,
    );
  }

  Widget _buildTable(BuildContext context, md.Element table) {
    final colors = context.colors;
    final rows = <TableRow>[];
    for (final section
        in (table.children ?? const <md.Node>[]).whereType<md.Element>()) {
      final isHeader = section.tag == 'thead';
      for (final tr
          in (section.children ?? const <md.Node>[]).whereType<md.Element>()) {
        if (tr.tag != 'tr') continue;
        final cells = (tr.children ?? const <md.Node>[])
            .whereType<md.Element>()
            .map((cell) {
              final style = PolyglotTypography.body(
                isHeader ? colors.textPrimary : colors.textSecondary,
                size: 12.5,
                weight: isHeader ? FontWeight.w600 : FontWeight.w400,
              );
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Text.rich(
                  TextSpan(
                    style: style,
                    children: _buildInlines(context, cell.children, style),
                  ),
                ),
              );
            })
            .toList(growable: false);
        if (cells.isNotEmpty) {
          rows.add(
            TableRow(
              decoration: BoxDecoration(
                color: isHeader ? colors.bgSubtle : Colors.transparent,
                border: Border(bottom: BorderSide(color: colors.borderSubtle)),
              ),
              children: cells,
            ),
          );
        }
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: rows,
      ),
    );
  }

  List<InlineSpan> _buildInlines(
    BuildContext context,
    List<md.Node>? nodes,
    TextStyle baseStyle,
  ) {
    if (nodes == null || nodes.isEmpty) return const [];
    final colors = context.colors;
    final spans = <InlineSpan>[];

    for (final node in nodes) {
      if (node is md.Text) {
        spans.add(TextSpan(text: node.text, style: baseStyle));
      } else if (node is md.Element) {
        switch (node.tag) {
          case 'strong':
            final bold = baseStyle.copyWith(fontWeight: FontWeight.w600);
            spans.add(
              TextSpan(
                style: bold,
                children: _buildInlines(context, node.children, bold),
              ),
            );
          case 'em':
            final italic = baseStyle.copyWith(fontStyle: FontStyle.italic);
            spans.add(
              TextSpan(
                style: italic,
                children: _buildInlines(context, node.children, italic),
              ),
            );
          case 'del':
            final strike = baseStyle.copyWith(
              decoration: TextDecoration.lineThrough,
            );
            spans.add(
              TextSpan(
                style: strike,
                children: _buildInlines(context, node.children, strike),
              ),
            );
          case 'code':
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: colors.bgSubtle,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: Text(
                    node.textContent,
                    style: PolyglotTypography.mono(
                      colors.textPrimary,
                      size: (baseStyle.fontSize ?? 14) - 1.5,
                      weight: FontWeight.w500,
                    ).copyWith(height: 1.25),
                  ),
                ),
              ),
            );
          case 'a':
            final linkStyle = baseStyle.copyWith(
              color: colors.accentPrimary,
              decoration: TextDecoration.underline,
              decorationColor: colors.accentPrimary.withValues(alpha: 0.5),
            );
            spans.add(
              TextSpan(
                style: linkStyle,
                children: _buildInlines(context, node.children, linkStyle),
              ),
            );
          case 'br':
            spans.add(const TextSpan(text: '\n'));
          default:
            spans.addAll(_buildInlines(context, node.children, baseStyle));
        }
      }
    }
    return spans;
  }
}

final class _CodeBlockCard extends StatefulWidget {
  const _CodeBlockCard({required this.language, required this.code});

  final String language;
  final String code;

  @override
  State<_CodeBlockCard> createState() => _CodeBlockCardState();
}

final class _CodeBlockCardState extends State<_CodeBlockCard> {
  bool _copied = false;

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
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
            padding: const EdgeInsets.fromLTRB(14, 7, 12, 7),
            child: Row(
              children: [
                Text(
                  widget.language.isNotEmpty ? widget.language : 'code',
                  style: PolyglotTypography.monoBadge(
                    colors.textMuted,
                    size: 11.5,
                  ),
                ),
                const Spacer(),
                PolyglotChip(
                  onTap: _copyCode,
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
                          size: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.borderSubtle),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(14),
            child: Text.rich(_highlightCode(widget.code, colors)),
          ),
        ],
      ),
    );
  }

  static final RegExp _tokenPattern = RegExp(
    r'(//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/|'
    r'"(?:\\.|[^"\\])*"|'
    r"'(?:\\.|[^'\\])*'|"
    r'\b(?:final|const|var|void|class|enum|sealed|extends|implements|return|if|else|switch|case|for|while|async|await|import|export|package|def|function|let|type|interface|struct|pub|fn|true|false|null|required|late|static|override)\b|'
    r'\b\d+(?:\.\d+)?\b)',
  );

  TextSpan _highlightCode(String code, PolyglotColors colors) {
    final base = PolyglotTypography.mono(colors.textPrimary, size: 12.5);
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _tokenPattern.allMatches(code)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(text: code.substring(cursor, match.start), style: base),
        );
      }
      final token = match.group(0)!;
      final Color tokenColor;
      if (token.startsWith('//') ||
          token.startsWith('/*') ||
          token.startsWith('#')) {
        tokenColor = colors.textMuted;
      } else if (token.startsWith('"') || token.startsWith("'")) {
        tokenColor = colors.statusOk;
      } else if (RegExp(r'^\d').hasMatch(token)) {
        tokenColor = colors.accentSecondary;
      } else {
        tokenColor = colors.accentPrimary;
      }
      spans.add(
        TextSpan(
          text: token,
          style: base.copyWith(color: tokenColor),
        ),
      );
      cursor = match.end;
    }

    if (cursor < code.length) {
      spans.add(TextSpan(text: code.substring(cursor), style: base));
    }
    return TextSpan(style: base, children: spans);
  }
}
