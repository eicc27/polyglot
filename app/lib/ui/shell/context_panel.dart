import 'package:material_ui/material_ui.dart';

import '../../infra/log_buffer.dart';
import '../design/polyglot_theme.dart';
import '../features/log/log_tab.dart';

/// Collapsible right Context Panel frame (collapsed by default per UI_SPEC).
///
/// Hosts the Log tab in M1; Review, Plan, and Changes tabs attach here in M2.
final class ContextPanel extends StatelessWidget {
  const ContextPanel({
    super.key,
    required this.isOpen,
    required this.logBuffer,
    this.width = expandedWidth,
    this.elevatedOverlay = false,
  });

  static const double expandedWidth = 340;

  final bool isOpen;
  final LogBuffer logBuffer;
  final double width;
  final bool elevatedOverlay;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ClipRect(
      child: AnimatedContainer(
        duration: PolyglotMotion.normal(context),
        curve: PolyglotMotion.easeOut,
        width: isOpen ? width : 0,
        child: OverflowBox(
          // Anchor on the left edge so collapsing slides the panel smoothly
          // off the right edge of the window instead of cropping from the left.
          alignment: Alignment.topLeft,
          minWidth: width,
          maxWidth: width,
          child: ExcludeFocus(
            excluding: !isOpen,
            child: IgnorePointer(
              ignoring: !isOpen,
              child: AnimatedOpacity(
                opacity: isOpen ? 1.0 : 0.0,
                duration: PolyglotMotion.fast(context),
                curve: PolyglotMotion.easeOut,
                child: Container(
                  width: width,
                  decoration: BoxDecoration(
                    color: colors.bgSubtle,
                    border: Border(
                      left: BorderSide(color: colors.borderSubtle),
                    ),
                    boxShadow: elevatedOverlay
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              offset: const Offset(-6, 0),
                              blurRadius: 24,
                              spreadRadius: -4,
                            ),
                          ]
                        : null,
                  ),
                  child: LogTab(logBuffer: logBuffer),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
