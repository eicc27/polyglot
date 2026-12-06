import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/polyglot_theme.dart';

/// 1:1 offset-preserving live-styled Markdown [TextEditingController].
///
/// Every character in [text] maps to the exact same UTF-16 offset in the
/// rendered [TextSpan], keeping desktop selection, undo/redo, CJK IME
/// composition, `/` slash-command triggers, and `@` mention triggers 100%
/// rock-solid while giving live Obsidian-style visual feedback for:
/// - `#` headings, `>` blockquotes, `- / * / 1.` lists
/// - `**bold**`, `*italic*`, `~~strikethrough~~`
/// - `` `inline code` `` and fenced ```code``` blocks
/// - `$math$` / `$$math$$` LaTeX expressions
/// - `[label](url)` links, leading `/commands`, and `@mentions`
final class MarkdownTextEditingController extends TextEditingController {
  MarkdownTextEditingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final baseStyle = style ?? PolyglotTypography.body(context.colors.textPrimary);
    final raw = value.text;
    if (raw.isEmpty) {
      return TextSpan(style: baseStyle, text: '');
    }

    // While an IME composing region is active, preserve Flutter's exact
    // composing underline so CJK/dead-key input never glitches.
    final composing = value.composing;
    if (withComposing &&
        composing.isValid &&
        !composing.isCollapsed &&
        composing.end <= raw.length) {
      return TextSpan(
        style: baseStyle,
        children: [
          ..._styleText(context, raw.substring(0, composing.start), baseStyle),
          TextSpan(
            text: raw.substring(composing.start, composing.end),
            style: baseStyle.copyWith(decoration: TextDecoration.underline),
          ),
          ..._styleText(context, raw.substring(composing.end), baseStyle),
        ],
      );
    }

    return TextSpan(
      style: baseStyle,
      children: _styleText(context, raw, baseStyle),
    );
  }

  static List<InlineSpan> _styleText(
    BuildContext context,
    String text,
    TextStyle baseStyle,
  ) {
    if (text.isEmpty) return const [];
    final colors = context.colors;
    final markerStyle = baseStyle.copyWith(
      color: colors.textMuted.withValues(alpha: 0.65),
      fontWeight: FontWeight.w400,
    );
    final codeStyle = PolyglotTypography.mono(
      colors.textPrimary,
      size: (baseStyle.fontSize ?? 14) - 1.0,
      height: baseStyle.height ?? 1.45,
    ).copyWith(backgroundColor: colors.bgSubtle);
    final fenceLineStyle = PolyglotTypography.mono(
      colors.textSecondary,
      size: (baseStyle.fontSize ?? 14) - 1.2,
      height: baseStyle.height ?? 1.45,
    ).copyWith(backgroundColor: colors.bgSubtle.withValues(alpha: 0.72));
    final mathStyle = PolyglotTypography.mono(
      colors.accentSecondary,
      size: (baseStyle.fontSize ?? 14) - 1.0,
      height: baseStyle.height ?? 1.45,
    );

    final spans = <InlineSpan>[];
    final lines = text.split('\n');
    var inFence = false;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trimLeft();
      final isFenceToggle =
          trimmed.startsWith('```') || trimmed.startsWith('~~~');

      if (isFenceToggle) {
        inFence = !inFence;
        spans.add(
          TextSpan(
            text: line,
            style: PolyglotTypography.mono(
              colors.accentSecondary,
              size: (baseStyle.fontSize ?? 14) - 1.2,
              height: baseStyle.height ?? 1.45,
            ),
          ),
        );
      } else if (inFence) {
        spans.add(TextSpan(text: line, style: fenceLineStyle));
      } else {
        spans.addAll(
          _styleMarkdownLine(
            line,
            isFirstLine: i == 0,
            baseStyle: baseStyle,
            markerStyle: markerStyle,
            codeStyle: codeStyle,
            mathStyle: mathStyle,
            colors: colors,
          ),
        );
      }

      if (i < lines.length - 1) {
        spans.add(TextSpan(text: '\n', style: baseStyle));
      }
    }
    return spans;
  }

  static List<InlineSpan> _styleMarkdownLine(
    String line, {
    required bool isFirstLine,
    required TextStyle baseStyle,
    required TextStyle markerStyle,
    required TextStyle codeStyle,
    required TextStyle mathStyle,
    required PolyglotColors colors,
  }) {
    if (line.isEmpty) return const [];

    // 1. Leading `/command` on the first line
    if (isFirstLine) {
      final cmdMatch = RegExp(r'^(/[a-zA-Z0-9_:\-\$]+)').firstMatch(line);
      if (cmdMatch != null) {
        final cmd = cmdMatch.group(1)!;
        return [
          TextSpan(
            text: cmd,
            style: PolyglotTypography.mono(
              colors.accentPrimary,
              size: (baseStyle.fontSize ?? 14) - 0.5,
              weight: FontWeight.w600,
              height: baseStyle.height ?? 1.45,
            ),
          ),
          ..._styleInlines(
            line.substring(cmd.length),
            baseStyle: baseStyle,
            markerStyle: markerStyle,
            codeStyle: codeStyle,
            mathStyle: mathStyle,
            colors: colors,
          ),
        ];
      }
    }

    // 2. ATX Heading (`# `, `## `, `### `, `#### `)
    final headingMatch = RegExp(r'^(#{1,6}\s+)(.*)$').firstMatch(line);
    if (headingMatch != null) {
      final hashes = headingMatch.group(1)!;
      final rest = headingMatch.group(2)!;
      final headingStyle = baseStyle.copyWith(fontWeight: FontWeight.w600);
      return [
        TextSpan(text: hashes, style: markerStyle),
        ..._styleInlines(
          rest,
          baseStyle: headingStyle,
          markerStyle: markerStyle,
          codeStyle: codeStyle,
          mathStyle: mathStyle,
          colors: colors,
        ),
      ];
    }

    // 3. Blockquote (`> `)
    final quoteMatch = RegExp(r'^(\s*>\s?)(.*)$').firstMatch(line);
    if (quoteMatch != null) {
      final prefix = quoteMatch.group(1)!;
      final rest = quoteMatch.group(2)!;
      final quoteStyle = baseStyle.copyWith(
        color: colors.textSecondary,
        fontStyle: FontStyle.italic,
      );
      return [
        TextSpan(
          text: prefix,
          style: baseStyle.copyWith(
            color: colors.accentSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        ..._styleInlines(
          rest,
          baseStyle: quoteStyle,
          markerStyle: markerStyle,
          codeStyle: codeStyle,
          mathStyle: mathStyle,
          colors: colors,
        ),
      ];
    }

    // 4. Unordered / ordered / task list prefix
    final listMatch = RegExp(
      r'^(\s*(?:[-*+]\s+(?:\[[ xX]\]\s+)?|\d+\.\s+))(.*)$',
    ).firstMatch(line);
    if (listMatch != null) {
      final bullet = listMatch.group(1)!;
      final rest = listMatch.group(2)!;
      return [
        TextSpan(
          text: bullet,
          style: baseStyle.copyWith(
            color: colors.accentSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        ..._styleInlines(
          rest,
          baseStyle: baseStyle,
          markerStyle: markerStyle,
          codeStyle: codeStyle,
          mathStyle: mathStyle,
          colors: colors,
        ),
      ];
    }

    return _styleInlines(
      line,
      baseStyle: baseStyle,
      markerStyle: markerStyle,
      codeStyle: codeStyle,
      mathStyle: mathStyle,
      colors: colors,
    );
  }

  static final RegExp _inlineTokenPattern = RegExp(
    r'(`[^`\n]+`)' // 1: inline code
    r'|(\$\$[^$\n]+\$\$|\$[^$\s][^$\n]*?\$)' // 2: LaTeX math
    r'|(\*\*[^*\n]+?\*\*|__[^_\n]+?__)' // 3: bold
    r'|(\*[^*\s][^*\n]*?\*|_[^_\s][^_\n]*?_)' // 4: italic
    r'|(~~[^~\n]+?~~)' // 5: strikethrough
    r'|(\[[^\]\n]+\]\([^)\n]+\))' // 6: markdown link
    r'|((?:^|(?<=\s))@[^\s@]+)', // 7: @workspace mention
  );

  static List<InlineSpan> _styleInlines(
    String text, {
    required TextStyle baseStyle,
    required TextStyle markerStyle,
    required TextStyle codeStyle,
    required TextStyle mathStyle,
    required PolyglotColors colors,
  }) {
    if (text.isEmpty) return const [];
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final m in _inlineTokenPattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, m.start), style: baseStyle),
        );
      }

      if (m.group(1) != null) {
        // `inline code`
        final raw = m.group(1)!;
        spans.add(TextSpan(text: '`', style: markerStyle));
        spans.add(
          TextSpan(text: raw.substring(1, raw.length - 1), style: codeStyle),
        );
        spans.add(TextSpan(text: '`', style: markerStyle));
      } else if (m.group(2) != null) {
        // $math$ / $$math$$
        spans.add(TextSpan(text: m.group(2)!, style: mathStyle));
      } else if (m.group(3) != null) {
        // **bold** / __bold__
        final raw = m.group(3)!;
        final delim = raw.substring(0, 2);
        spans.add(TextSpan(text: delim, style: markerStyle));
        spans.add(
          TextSpan(
            text: raw.substring(2, raw.length - 2),
            style: baseStyle.copyWith(fontWeight: FontWeight.w600),
          ),
        );
        spans.add(TextSpan(text: delim, style: markerStyle));
      } else if (m.group(4) != null) {
        // *italic* / _italic_
        final raw = m.group(4)!;
        final delim = raw.substring(0, 1);
        spans.add(TextSpan(text: delim, style: markerStyle));
        spans.add(
          TextSpan(
            text: raw.substring(1, raw.length - 1),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
        spans.add(TextSpan(text: delim, style: markerStyle));
      } else if (m.group(5) != null) {
        // ~~strike~~
        final raw = m.group(5)!;
        spans.add(TextSpan(text: '~~', style: markerStyle));
        spans.add(
          TextSpan(
            text: raw.substring(2, raw.length - 2),
            style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
          ),
        );
        spans.add(TextSpan(text: '~~', style: markerStyle));
      } else if (m.group(6) != null) {
        // [label](url)
        final raw = m.group(6)!;
        final split = raw.indexOf('](');
        spans.add(TextSpan(text: '[', style: markerStyle));
        spans.add(
          TextSpan(
            text: raw.substring(1, split),
            style: baseStyle.copyWith(
              color: colors.accentPrimary,
              decoration: TextDecoration.underline,
            ),
          ),
        );
        spans.add(TextSpan(text: raw.substring(split), style: markerStyle));
      } else if (m.group(7) != null) {
        // @mention
        spans.add(
          TextSpan(
            text: m.group(7)!,
            style: PolyglotTypography.mono(
              colors.accentPrimary,
              size: (baseStyle.fontSize ?? 14) - 0.8,
              weight: FontWeight.w500,
              height: baseStyle.height ?? 1.45,
            ),
          ),
        );
      }

      cursor = m.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return spans;
  }
}

/// Reusable desktop Markdown editing actions for any [TextEditingController].
abstract final class MarkdownInputActions {
  /// Returns true when [text] contains non-trivial Markdown constructs so the
  /// composer can surface its subtle `Preview` toggle automatically.
  static bool containsMarkdownSyntax(String text) {
    if (text.trim().isEmpty) return false;
    return RegExp(
      r'(^#{1,6}\s|\*\*|__|`|```|^>\s|^[-*+]\s|^\d+\.\s|\$[^$\n]+\$|\[[^\]]+\]\([^)]+\))',
      multiLine: true,
    ).hasMatch(text);
  }

  /// Wraps the current selection with [prefix] and [suffix] (or toggles them
  /// off if already wrapped), placing the caret cleanly inside when empty.
  static void wrapSelection(
    TextEditingController controller,
    String prefix,
    String suffix,
  ) {
    final text = controller.text;
    final sel = controller.selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final selected = text.substring(start, end);

    // Toggle off if already enclosed by prefix/suffix
    if (start >= prefix.length &&
        end + suffix.length <= text.length &&
        text.substring(start - prefix.length, start) == prefix &&
        text.substring(end, end + suffix.length) == suffix) {
      final updated =
          text.substring(0, start - prefix.length) +
          selected +
          text.substring(end + suffix.length);
      controller.value = TextEditingValue(
        text: updated,
        selection: TextSelection(
          baseOffset: start - prefix.length,
          extentOffset: end - prefix.length,
        ),
      );
      return;
    }

    final updated =
        '${text.substring(0, start)}$prefix$selected$suffix${text.substring(end)}';
    final nextBase = start + prefix.length;
    final nextExtent = nextBase + selected.length;
    controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection(baseOffset: nextBase, extentOffset: nextExtent),
    );
  }

  /// Inserts `[selected](url)` — automatically pasting an `http(s)://` URL from
  /// the clipboard when available.
  static Future<void> insertLink(TextEditingController controller) async {
    String url = 'https://';
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final clipText = clip?.text?.trim() ?? '';
      if (clipText.startsWith('http://') ||
          clipText.startsWith('https://') ||
          clipText.startsWith('file://')) {
        url = clipText;
      }
    } catch (_) {
      // Ignore clipboard failures in headless tests.
    }

    final text = controller.text;
    final sel = controller.selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final selected = text.substring(start, end);
    final label = selected.isNotEmpty ? selected : 'link';
    final inserted = '[$label]($url)';
    final updated =
        '${text.substring(0, start)}$inserted${text.substring(end)}';

    final selStart = selected.isNotEmpty
        ? start + label.length + 3
        : start + 1;
    final selEnd = selected.isNotEmpty
        ? selStart + url.length
        : selStart + label.length;
    controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection(baseOffset: selStart, extentOffset: selEnd),
    );
  }

  /// Smart list & blockquote continuation on `Shift+Enter`.
  /// Returns `true` if handled (preventing raw newline duplication).
  static bool handleSmartNewline(TextEditingController controller) {
    final text = controller.text;
    final sel = controller.selection;
    if (!sel.isValid || !sel.isCollapsed) return false;
    final cursor = sel.baseOffset.clamp(0, text.length);
    final lineStart = text.lastIndexOf('\n', cursor == 0 ? 0 : cursor - 1);
    final startIdx = (cursor > 0 && lineStart >= 0) ? lineStart + 1 : 0;
    final currentLine = text.substring(startIdx, cursor);

    // Match unordered bullet (`- `, `* `, `+ `), task (`- [ ] `), quote (`> `),
    // or numbered list (`1. `).
    final match = RegExp(
      r'^(\s*)(?:([-*+])\s+(\[[ xX]\]\s+)?|(\d+)\.\s+|(>\s?))(.*)$',
    ).firstMatch(currentLine);
    if (match == null) return false;

    final indent = match.group(1) ?? '';
    final bullet = match.group(2);
    final checkbox = match.group(3);
    final numStr = match.group(4);
    final quote = match.group(5);
    final body = match.group(6) ?? '';

    // Pressing Shift+Enter on an empty list item exits the list cleanly.
    if (body.trim().isEmpty) {
      final updated = text.substring(0, startIdx) + text.substring(cursor);
      controller.value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(offset: startIdx),
      );
      return true;
    }

    final nextPrefix = bullet != null
        ? '$indent$bullet ${checkbox != null ? '[ ] ' : ''}'
        : (numStr != null
              ? '$indent${(int.tryParse(numStr) ?? 1) + 1}. '
              : '$indent${quote ?? '> '}');
    final insert = '\n$nextPrefix';
    final updated =
        '${text.substring(0, cursor)}$insert${text.substring(cursor)}';
    controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: cursor + insert.length),
    );
    return true;
  }
}
