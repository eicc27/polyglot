import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';
import '../preview/code_highlight_bridge.dart';

/// Aerospace syntax-highlighted code fence card powered by our shared
/// `re_highlight` palette (`PolyglotCodeHighlight`).
final class MarkdownCodeCard extends StatefulWidget {
  const MarkdownCodeCard({
    super.key,
    required this.language,
    required this.code,
    this.trailingActions = const [],
  });

  final String language;
  final String code;
  final List<Widget> trailingActions;

  @override
  State<MarkdownCodeCard> createState() => _MarkdownCodeCardState();
}

final class _MarkdownCodeCardState extends State<MarkdownCodeCard> {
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
    final isDark = context.isDark;
    final baseStyle = PolyglotTypography.mono(
      colors.textPrimary,
      size: 12.5,
      height: 1.5,
    );
    final highlighted = PolyglotCodeHighlight.highlightToTextSpan(
      code: widget.code,
      baseStyle: baseStyle,
      colors: colors,
      isDark: isDark,
      languageHint: widget.language,
    );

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
                Text(
                  widget.language.isNotEmpty ? widget.language : 'code',
                  style: PolyglotTypography.monoBadge(
                    colors.textMuted,
                    size: 11,
                  ),
                ),
                const Spacer(),
                for (final action in widget.trailingActions) ...[
                  action,
                  const SizedBox(width: 6),
                ],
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
            child: Text.rich(highlighted, softWrap: false),
          ),
        ],
      ),
    );
  }
}
