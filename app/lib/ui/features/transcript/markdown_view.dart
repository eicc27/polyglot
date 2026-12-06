import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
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
      child: segments.length == 1 && !segments.first.isHtmlBlock
          ? _buildGptMarkdown(context, segments.first.content, bodyStyle)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < segments.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  if (segments[i].isHtmlBlock)
                    MarkdownHtmlBlock(
                      html: segments[i].content,
                      onTapUrl: (url) async {
                        _handleLinkTap(url, url);
                        return true;
                      },
                    )
                  else
                    _buildGptMarkdown(context, segments[i].content, bodyStyle),
                ],
              ],
            ),
    );

    if (!selectable) return content;
    return SelectionArea(child: content);
  }

  Widget _buildGptMarkdown(
    BuildContext context,
    String markdown,
    TextStyle bodyStyle,
  ) {
    final colors = context.colors;
    return GptMarkdown(
      markdown,
      style: bodyStyle,
      isStreaming: isStreaming,
      useDollarSignsForLatex: true,
      html: true,
      autolink: true,
      onLinkTap: _handleLinkTap,
      codeBuilder: (ctx, name, code, closed) {
        final lang = name.trim().toLowerCase();
        if (MarkdownMermaidCard.handlesFenceLanguage(lang)) {
          return MarkdownMermaidCard(
            source: code,
            isStreaming: isStreaming || !closed,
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
                    Text(
                      labelText,
                      style: PolyglotTypography.mono(
                        colors.accentPrimary,
                        size: 11.5,
                        weight: FontWeight.w500,
                        height: 1.2,
                      ),
                    ),
                    if (rangeLabel != null) ...[
                      const SizedBox(width: 5),
                      Text(
                        rangeLabel,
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

    final linkStyle = details.style.copyWith(
      color: colors.accentPrimary,
      decoration: TextDecoration.underline,
      decorationColor: colors.accentPrimary.withValues(alpha: 0.5),
    );
    return TextSpan(
      text: details.label.isNotEmpty ? details.label : details.url,
      style: linkStyle,
      recognizer: TapGestureRecognizer()
        ..onTap = () => _handleLinkTap(details.url, details.label),
    );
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
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => onOpenImage?.call(trimmed),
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

  /// Extracts top-level standalone HTML container blocks (`<details>...</details>`,
  /// `<table>...</table>`, `<div>...</div>`) outside fenced code blocks so
  /// `flutter_widget_from_html_core` renders them cleanly while `gpt_markdown`
  /// handles all Markdown, LaTeX, and Mermaid prose around them.
  static List<({bool isHtmlBlock, String content})> _splitRawHtmlSegments(
    String input,
  ) {
    if (!input.contains('<details') &&
        !input.contains('<table') &&
        !input.contains('<div')) {
      return [(isHtmlBlock: false, content: input)];
    }

    final lines = input.split('\n');
    final segments = <({bool isHtmlBlock, String content})>[];
    final buf = StringBuffer();
    var inFence = false;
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
        final openMatch = RegExp(
          r'^<(details|table|div)(?:\s|>|$)',
          caseSensitive: false,
        ).firstMatch(trimmed);
        if (openMatch != null) {
          flush(isHtml: false);
          openHtmlTag = openMatch.group(1)!.toLowerCase();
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
        htmlDepth += _tagDepthDelta(line, openHtmlTag);
        if (htmlDepth <= 0) {
          flush(isHtml: true);
          openHtmlTag = null;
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
      '<$tag(?:\\s|>|\$)',
      caseSensitive: false,
    ).allMatches(line).length;
    final closes = RegExp(
      '</$tag\\s*>',
      caseSensitive: false,
    ).allMatches(line).length;
    return opens - closes;
  }
}
