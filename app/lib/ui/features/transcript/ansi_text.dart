import 'package:material_ui/material_ui.dart';

import '../../design/polyglot_theme.dart';

/// Parses ANSI SGR escape sequences (`\x1B[...m`) into themed [TextSpan]s
/// mapped cleanly to Polyglot's Dark and Light aerospace color palettes.
final class AnsiText extends StatelessWidget {
  const AnsiText({
    super.key,
    required this.data,
    this.fontSize = 11.5,
    this.selectable = true,
  });

  final String data;
  final double fontSize;
  final bool selectable;

  static final RegExp _sgrPattern = RegExp(r'\x1B\[([0-9;]*)m');

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final base = PolyglotTypography.mono(
      colors.textSecondary,
      size: fontSize,
      height: 1.4,
    );
    final span = _parseAnsi(data, base, colors, isDark: isDark);
    if (selectable) {
      return SelectableText.rich(span);
    }
    return Text.rich(span);
  }

  TextSpan _parseAnsi(
    String input,
    TextStyle base,
    PolyglotColors colors, {
    required bool isDark,
  }) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    Color? fg;
    var bold = false;
    var dim = false;
    var italic = false;
    var underline = false;

    TextStyle currentStyle() {
      var effectiveColor = fg ?? base.color!;
      if (dim) {
        effectiveColor = effectiveColor.withValues(alpha: 0.65);
      }
      return base.copyWith(
        color: effectiveColor,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        decoration: underline ? TextDecoration.underline : TextDecoration.none,
      );
    }

    for (final match in _sgrPattern.allMatches(input)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: input.substring(cursor, match.start),
            style: currentStyle(),
          ),
        );
      }
      final rawCodes = match.group(1) ?? '';
      final codes = rawCodes.isEmpty
          ? const [0]
          : rawCodes
                .split(';')
                .map((part) => int.tryParse(part) ?? 0)
                .toList(growable: false);

      for (final code in codes) {
        switch (code) {
          case 0:
            fg = null;
            bold = false;
            dim = false;
            italic = false;
            underline = false;
          case 1:
            bold = true;
          case 2:
            dim = true;
          case 3:
            italic = true;
          case 4:
            underline = true;
          case 22:
            bold = false;
            dim = false;
          case 23:
            italic = false;
          case 24:
            underline = false;
          case 39:
            fg = null;
          default:
            final mapped = _ansiColor(code, colors, isDark: isDark);
            if (mapped != null) fg = mapped;
        }
      }
      cursor = match.end;
    }

    if (cursor < input.length) {
      spans.add(
        TextSpan(text: input.substring(cursor), style: currentStyle()),
      );
    }
    return TextSpan(style: base, children: spans);
  }

  Color? _ansiColor(
    int code,
    PolyglotColors colors, {
    required bool isDark,
  }) => switch (code) {
    30 => isDark ? const Color(0xFF565E72) : const Color(0xFF181B22),
    31 || 91 => colors.statusDanger,
    32 || 92 => colors.statusOk,
    33 || 93 => colors.accentSecondary,
    34 || 94 => isDark ? const Color(0xFF5B9BFF) : const Color(0xFF0B3D91),
    35 || 95 => isDark ? const Color(0xFFC58AF9) : const Color(0xFF7B3FA0),
    36 || 96 => isDark ? const Color(0xFF56C2C6) : const Color(0xFF1B7A80),
    37 || 97 => colors.textPrimary,
    90 => colors.textMuted,
    _ => null,
  };
}
