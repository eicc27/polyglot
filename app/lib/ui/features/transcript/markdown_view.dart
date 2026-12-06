import 'dart:async';
import 'dart:io';

import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';

import '../../../infra/desktop_window.dart';
import '../../../infra/platform_browser.dart';
import '../../../session/goal_format.dart';
import '../../design/file_icon_theme.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../markdown/markdown_code_card.dart';
import '../markdown/markdown_html_block.dart';
import '../markdown/markdown_mermaid_card.dart';
import '../markdown/markdown_theme.dart';

/// Unified Aerospace Markdown renderer shared across Agent Output, User
/// Prompts, Markdown Preview Plugin, and Composer Preview.
///
/// Orchestrates modular pure-Dart renderers:
/// - `gpt_markdown` for streaming-safe GFM, tables, alerts, task lists & LaTeX
/// - [MarkdownMermaidCard] (`mermaid_flutter`) for 28 Mermaid & process graphs
/// - [MarkdownHtmlBlock] (`flutter_widget_from_html_core`) for HTML blocks
/// - [MarkdownCodeCard] (`re_highlight`) for 180+ syntax-highlighted languages
/// - Clickable `file://#L` chips and `https://` links
final class PolyglotMarkdownView extends StatelessWidget {
  const PolyglotMarkdownView({
    super.key,
    required this.data,
    this.isStreaming = false,
    this.workspacePath,
    this.onOpenFileLink,
    this.onOpenImage,
    this.selectable = true,
    this.baseTextStyle,
  });

  final String data;
  final bool isStreaming;
  final String? workspacePath;

  /// Invoked when the user clicks a `file://` or workspace path link.
  final ValueChanged<FileLinkTarget>? onOpenFileLink;

  /// Invoked when the user clicks an inline image (`path` or `url`).
  final ValueChanged<String>? onOpenImage;
  final bool selectable;
  final TextStyle? baseTextStyle;

  void _handleLinkTap(String url, String title) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      unawaited(PlatformBrowser.openUrl(trimmed));
      return;
    }
    final target = FileLinkTarget.parse(trimmed, workspacePath: workspacePath);
    if (target != null) {
      if (onOpenFileLink != null) {
        onOpenFileLink!(target);
      } else {
        unawaited(
          DesktopWindow.openInDefaultApp(
            target.path,
            workspacePath: workspacePath,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sanitized = GoalPromptFormat.stripHtmlComments(
      data,
      hideTrailingPartialGoalMarker: isStreaming,
    );
    if (sanitized.trim().isEmpty) return const SizedBox.shrink();

    final colors = context.colors;
    final isDark = context.isDark;
    final bodyStyle =
        baseTextStyle ?? PolyglotTypography.body(colors.textPrimary);
    final mdTheme = PolyglotMarkdownTheme.themeData(
      context,
      colors: colors,
      isDark: isDark,
    );

    final segments = _splitRawHtmlSegments(sanitized);
    final content = GptMarkdownTheme(
      gptThemeData: mdTheme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            if (segments[i].isHtmlBlock)
              _buildHtmlSegment(
                segments[i].content,
                segmentIsStreaming: isStreaming && i == segments.length - 1,
              )
            else
              _buildGptMarkdown(
                context,
                segments[i].content,
                bodyStyle,
                segmentIsStreaming: isStreaming && i == segments.length - 1,
              ),
          ],
        ],
      ),
    );

    if (!selectable) return content;
    return SelectionArea(child: content);
  }

  Widget _buildHtmlSegment(String html, {required bool segmentIsStreaming}) {
    final details = _parseDetailsBlock(html);
    if (details != null) {
      return _MarkdownDetailsBlock(
        summary: details.summary,
        body: details.body,
        initiallyOpen: details.initiallyOpen,
        isStreaming: segmentIsStreaming,
        workspacePath: workspacePath,
        onOpenFileLink: onOpenFileLink,
        onOpenImage: onOpenImage,
        baseTextStyle: baseTextStyle,
      );
    }
    return MarkdownHtmlBlock(
      html: html,
      onTapUrl: (url) async {
        _handleLinkTap(url, url);
        return true;
      },
    );
  }

  Widget _buildGptMarkdown(
    BuildContext context,
    String markdown,
    TextStyle bodyStyle, {
    required bool segmentIsStreaming,
  }) {
    final colors = context.colors;
    return GptMarkdown(
      markdown,
      style: bodyStyle,
      isStreaming: segmentIsStreaming,
      useDollarSignsForLatex: true,
      html: true,
      autolink: true,
      onLinkTap: _handleLinkTap,
      codeBuilder: (ctx, name, code, closed) {
        final lang = name.trim().toLowerCase();
        if (MarkdownMermaidCard.handlesFenceLanguage(lang)) {
          return MarkdownMermaidCard(
            source: code,
            isStreaming: segmentIsStreaming || !closed,
          );
        }
        if (lang == 'html' && closed) {
          return MarkdownHtmlBlock(
            html: code,
            initiallyRendered: false,
            showCardChrome: true,
            onTapUrl: (url) async {
              _handleLinkTap(url, url);
              return true;
            },
          );
        }
        return MarkdownCodeCard(language: name.trim(), code: code);
      },
      inlineLinkBuilder: (details) =>
          _buildInteractiveLinkSpan(context, colors, details),
      imageBuilder: (ctx, imageUrl, width, height) =>
          _buildInlineImage(ctx, colors, imageUrl),
    );
  }

  InlineSpan _buildInteractiveLinkSpan(
    BuildContext context,
    PolyglotColors colors,
    LinkBuildDetails details,
  ) {
    final fileTarget = FileLinkTarget.parse(
      details.url,
      workspacePath: workspacePath,
    );
    if (fileTarget != null && !details.isAutolink) {
      final rangeLabel = fileTarget.lineRangeLabel;
      final labelText = details.label.isNotEmpty
          ? details.label
          : fileTarget.path;
      return WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1.5),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _handleLinkTap(details.url, details.label),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 260),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.bgSubtle,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: colors.borderSubtle.withValues(alpha: 0.9),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    PolyglotFileIcon(filePath: fileTarget.path, size: 12),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        labelText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PolyglotTypography.mono(
                          colors.accentPrimary,
                          size: 11.5,
                          weight: FontWeight.w500,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (rangeLabel != null) ...[
                      const SizedBox(width: 5),
                      Text(
                        rangeLabel,
                        maxLines: 1,
                        softWrap: false,
                        style: PolyglotTypography.mono(
                          colors.textMuted,
                          size: 10.5,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return details.defaultSpan();
  }

  Widget _buildInlineImage(
    BuildContext context,
    PolyglotColors colors,
    String imageUrl,
  ) {
    final trimmed = imageUrl.trim();
    final isRemote =
        trimmed.startsWith('http://') || trimmed.startsWith('https://');
    Widget imgWidget;
    if (isRemote) {
      imgWidget = Image.network(
        trimmed,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _brokenImageTile(colors, trimmed),
      );
    } else {
      final resolved = DesktopWindow.resolveLocalPath(
        trimmed,
        workspacePath: workspacePath,
      );
      final file = File(resolved);
      imgWidget = file.existsSync()
          ? Image.file(
              file,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => _brokenImageTile(colors, trimmed),
            )
          : _brokenImageTile(colors, trimmed);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MouseRegion(
        cursor: onOpenImage != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: onOpenImage != null ? () => onOpenImage!(trimmed) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280, maxWidth: 520),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: imgWidget,
            ),
          ),
        ),
      ),
    );
  }

  Widget _brokenImageTile(PolyglotColors colors, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: colors.bgSubtle,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: colors.borderSubtle),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(PolyglotIcons.file, size: 13, color: colors.textMuted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PolyglotTypography.mono(colors.textMuted, size: 11),
          ),
        ),
      ],
    ),
  );

  static final RegExp _rawHtmlPrecheck = RegExp(
    r'<(?:details|table|div|figure|iframe|svg)\b',
    caseSensitive: false,
  );

  static final RegExp _rawHtmlOpenTag = RegExp(
    r'^<(details|table|div|figure|iframe|svg)(?:\s|>|$)',
    caseSensitive: false,
  );

  static final RegExp _detailsOpenPattern = RegExp(
    r'^<details(\s[^>]*)?>',
    caseSensitive: false,
  );

  static final RegExp _detailsOpenAttrPattern = RegExp(
    r'''(?:^|\s)open(?:\s*=\s*(?:"[^"]*"|'[^']*'|\S+))?(?=\s|$)''',
    caseSensitive: false,
  );

  static final RegExp _detailsClosePattern = RegExp(
    r'</details\s*>\s*$',
    caseSensitive: false,
  );

  static final RegExp _summaryTagPattern = RegExp(
    r'^\s*<summary(?:\s[^>]*)?>([\s\S]*?)</summary\s*>',
    caseSensitive: false,
  );

  /// Extracts top-level standalone HTML container blocks (`<details>...</details>`,
  /// `<table>...</table>`, `<div>...</div>`, `<figure>`, `<iframe>`, `<svg>`)
  /// outside fenced code blocks so `<details>` renders with nested Markdown
  /// support and other HTML blocks render cleanly via
  /// `flutter_widget_from_html_core`.
  static List<({bool isHtmlBlock, String content})> _splitRawHtmlSegments(
    String input,
  ) {
    if (!_rawHtmlPrecheck.hasMatch(input)) {
      return [(isHtmlBlock: false, content: input)];
    }

    final lines = input.split('\n');
    final segments = <({bool isHtmlBlock, String content})>[];
    final buf = StringBuffer();
    var inFence = false;
    var inInnerFence = false;
    String? openHtmlTag;
    var htmlDepth = 0;

    void flush({required bool isHtml}) {
      final text = buf.toString();
      if (text.trim().isNotEmpty) {
        segments.add((isHtmlBlock: isHtml, content: text));
      }
      buf.clear();
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      if (openHtmlTag == null &&
          (trimmed.startsWith('```') || trimmed.startsWith('~~~'))) {
        inFence = !inFence;
      }

      if (!inFence && openHtmlTag == null) {
        final openMatch = _rawHtmlOpenTag.firstMatch(trimmed);
        if (openMatch != null) {
          flush(isHtml: false);
          openHtmlTag = openMatch.group(1)!.toLowerCase();
          inInnerFence = false;
          htmlDepth = _tagDepthDelta(line, openHtmlTag);
          buf.writeln(line);
          if (htmlDepth <= 0) {
            flush(isHtml: true);
            openHtmlTag = null;
          }
          continue;
        }
      } else if (openHtmlTag != null) {
        buf.writeln(line);
        if (openHtmlTag == 'details' &&
            (trimmed.startsWith('```') || trimmed.startsWith('~~~'))) {
          inInnerFence = !inInnerFence;
        } else if (!inInnerFence) {
          htmlDepth += _tagDepthDelta(line, openHtmlTag);
          if (htmlDepth <= 0) {
            flush(isHtml: true);
            openHtmlTag = null;
            inInnerFence = false;
          }
        }
        continue;
      }

      buf.writeln(line);
    }

    flush(isHtml: openHtmlTag != null);
    return segments.isEmpty
        ? [(isHtmlBlock: false, content: input)]
        : segments;
  }

  static int _tagDepthDelta(String line, String tag) {
    final opens = RegExp(
      '<$tag(?:\\s[^>]*)?(?<!/)>',
      caseSensitive: false,
    ).allMatches(line).length;
    final unclosedLineOpen = RegExp(
      '<$tag(?:\\s[^>]*)?\$',
      caseSensitive: false,
    ).hasMatch(line)
        ? 1
        : 0;
    final closes = RegExp(
      '</$tag\\s*>',
      caseSensitive: false,
    ).allMatches(line).length;
    return opens + unclosedLineOpen - closes;
  }

  static ({bool initiallyOpen, String summary, String body})? _parseDetailsBlock(
    String raw,
  ) {
    final trimmed = raw.trim();
    final openMatch = _detailsOpenPattern.firstMatch(trimmed);
    if (openMatch == null) return null;

    final attrs = openMatch.group(1) ?? '';
    final initiallyOpen = _detailsOpenAttrPattern.hasMatch(attrs);

    var inner = trimmed.substring(openMatch.end);
    final closeMatch = _detailsClosePattern.firstMatch(inner);
    if (closeMatch != null) {
      inner = inner.substring(0, closeMatch.start);
    }

    var summary = 'Details';
    final summaryMatch = _summaryTagPattern.firstMatch(inner);
    if (summaryMatch != null) {
      final extracted = _decodeBasicEntities(
        summaryMatch.group(1)!.replaceAll(RegExp(r'<[^>]+>'), ''),
      ).trim();
      if (extracted.isNotEmpty) {
        summary = extracted;
      }
      inner = inner.substring(summaryMatch.end);
    }

    return (initiallyOpen: initiallyOpen, summary: summary, body: inner.trim());
  }

  static String _decodeBasicEntities(String text) => text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ');
}

final class _MarkdownDetailsBlock extends StatefulWidget {
  const _MarkdownDetailsBlock({
    required this.summary,
    required this.body,
    required this.initiallyOpen,
    required this.isStreaming,
    required this.workspacePath,
    required this.onOpenFileLink,
    required this.onOpenImage,
    required this.baseTextStyle,
  });

  final String summary;
  final String body;
  final bool initiallyOpen;
  final bool isStreaming;
  final String? workspacePath;
  final ValueChanged<FileLinkTarget>? onOpenFileLink;
  final ValueChanged<String>? onOpenImage;
  final TextStyle? baseTextStyle;

  @override
  State<_MarkdownDetailsBlock> createState() => _MarkdownDetailsBlockState();
}

final class _MarkdownDetailsBlockState extends State<_MarkdownDetailsBlock> {
  late bool _expanded;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyOpen;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              child: ColoredBox(
                color: _hovered
                    ? colors.bgHover.withValues(alpha: 0.6)
                    : Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _expanded
                            ? PolyglotIcons.chevronDown
                            : PolyglotIcons.chevronRight,
                        size: 16,
                        color: colors.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.summary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PolyglotTypography.uiLabel(
                            colors.textPrimary,
                            size: 13,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_expanded && widget.body.isNotEmpty) ...[
            Divider(height: 1, thickness: 1, color: colors.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: PolyglotMarkdownView(
                data: widget.body,
                isStreaming: widget.isStreaming,
                workspacePath: widget.workspacePath,
                onOpenFileLink: widget.onOpenFileLink,
                onOpenImage: widget.onOpenImage,
                selectable: false,
                baseTextStyle: widget.baseTextStyle,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
