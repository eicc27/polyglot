import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_zoom/photo_zoom.dart';

import '../../../../infra/file_preview_loader.dart';
import '../../../design/polyglot_theme.dart';
import '../../../design/primitives.dart';
import '../preview_plugin.dart';

/// Backdrop style behind transparent PNG/WebP/SVG previews.
enum ImageStageBackdrop { dark, light, checker }

/// Picture & Vector Viewer plugin combining:
/// - `photo_zoom 1.2.4` (`PhotoView` with cursor-anchored desktop mouse-wheel
///   zoom, drag pan, rotate, and fit/100% presets) for raster & animated images
/// - `flutter_svg` for crisp vector SVG previews with background-stage toggle
///
/// Built behind a clean Polyglot chrome layer so additional image plugins
/// (e.g. an `extended_image` crop/annotate preset) can plug into the exact same
/// toolbar and lightbox architecture.
final class ImageMediaPreviewPlugin extends FilePreviewPlugin {
  const ImageMediaPreviewPlugin();

  static const String pluginId = 'image-media';

  @override
  String get id => pluginId;

  @override
  String get displayName => 'Visual';

  @override
  IconData get icon => Icons.image_outlined;

  @override
  PreviewSurface get defaultSurface => PreviewSurface.both;

  @override
  int matchPriority(FilePreviewDescriptor file) {
    if (file.isSvg) return 100;
    if (file.isImage) return 100;
    return 0;
  }

  @override
  Widget buildView(BuildContext context, PreviewPluginContext pluginContext) =>
      PolyglotImageViewerCanvas(
        descriptor: pluginContext.payload.descriptor,
        bytes: pluginContext.payload.bytes,
        svgText: pluginContext.payload.text,
        filePath: pluginContext.request.path,
        onOpenLightbox: () => pluginContext.onOpenImageLightbox(
          pluginContext.request.path,
          bytes: pluginContext.payload.bytes,
          displayName: pluginContext.payload.descriptor.displayName,
        ),
      );
}

/// Reusable interactive image/SVG canvas with Polyglot Aerospace controls
/// (`− 100% + Fit`, Rotate 90°, Dark/Light/Checker stage backdrop, and
/// Lightbox pop-out).
final class PolyglotImageViewerCanvas extends StatefulWidget {
  const PolyglotImageViewerCanvas({
    super.key,
    required this.descriptor,
    this.bytes,
    this.svgText,
    this.filePath,
    this.showLightboxButton = true,
    this.onOpenLightbox,
  });

  final FilePreviewDescriptor descriptor;
  final Uint8List? bytes;
  final String? svgText;
  final String? filePath;
  final bool showLightboxButton;
  final VoidCallback? onOpenLightbox;

  @override
  State<PolyglotImageViewerCanvas> createState() =>
      _PolyglotImageViewerCanvasState();
}

final class _PolyglotImageViewerCanvasState
    extends State<PolyglotImageViewerCanvas> {
  final PhotoViewController _photoController = PhotoViewController();
  ImageStageBackdrop _backdrop = ImageStageBackdrop.dark;
  double _svgScale = 2.0;
  int _quarterTurns = 0;

  @override
  void dispose() {
    _photoController.dispose();
    super.dispose();
  }

  void _zoomBy(double factor) {
    if (widget.descriptor.isSvg) {
      setState(() => _svgScale = (_svgScale * factor).clamp(0.5, 10.0));
      return;
    }
    final current = _photoController.scale ?? 1.0;
    _photoController.scale = (current * factor).clamp(0.15, 12.0);
  }

  void _resetFit() {
    if (widget.descriptor.isSvg) {
      setState(() {
        _svgScale = 2.0;
        _quarterTurns = 0;
      });
      return;
    }
    _photoController.reset();
    setState(() => _quarterTurns = 0);
  }

  void _rotate90() {
    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
    if (!widget.descriptor.isSvg) {
      _photoController.rotation = _quarterTurns * (math.pi / 2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isSvg = widget.descriptor.isSvg;
    final stageColor = switch (_backdrop) {
      ImageStageBackdrop.dark => const Color(0xFF14171F),
      ImageStageBackdrop.light => const Color(0xFFF7F4EE),
      ImageStageBackdrop.checker => colors.bgCanvas,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact zoom / rotate / stage controls
        Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
          color: colors.bgSubtle.withValues(alpha: 0.65),
          child: Row(
            children: [
              _StageControlPill(
                label: '−',
                tooltip: 'Zoom out',
                onTap: () => _zoomBy(0.8),
              ),
              const SizedBox(width: 4),
              ValueListenableBuilder<PhotoViewControllerValue>(
                valueListenable: _photoController,
                builder: (_, val, _) {
                  final pct = isSvg
                      ? '${(_svgScale * 100).round()}%'
                      : '${((val.scale ?? 1.0) * 100).round()}%';
                  return SizedBox(
                    width: 44,
                    child: Text(
                      pct,
                      textAlign: TextAlign.center,
                      style: PolyglotTypography.monoBadge(
                        colors.textSecondary,
                        size: 10.5,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 4),
              _StageControlPill(
                label: '+',
                tooltip: 'Zoom in',
                onTap: () => _zoomBy(1.25),
              ),
              const SizedBox(width: 6),
              _StageControlPill(
                label: 'Fit',
                tooltip: 'Reset zoom & rotation',
                onTap: _resetFit,
              ),
              const SizedBox(width: 4),
              PolyglotIconButton(
                icon: Icons.rotate_right_rounded,
                tooltip: 'Rotate 90°',
                size: 13.5,
                padding: const EdgeInsets.all(4),
                onPressed: _rotate90,
              ),
              const Spacer(),
              // Stage backdrop toggle
              Container(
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
                    _BackdropChip(
                      label: 'Dark',
                      selected: _backdrop == ImageStageBackdrop.dark,
                      onTap: () =>
                          setState(() => _backdrop = ImageStageBackdrop.dark),
                    ),
                    _BackdropChip(
                      label: 'Light',
                      selected: _backdrop == ImageStageBackdrop.light,
                      onTap: () =>
                          setState(() => _backdrop = ImageStageBackdrop.light),
                    ),
                    _BackdropChip(
                      label: 'Grid',
                      selected: _backdrop == ImageStageBackdrop.checker,
                      onTap: () => setState(
                        () => _backdrop = ImageStageBackdrop.checker,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.showLightboxButton &&
                  widget.onOpenLightbox != null &&
                  !isSvg) ...[
                const SizedBox(width: 6),
                PolyglotIconButton(
                  icon: Icons.open_in_full_rounded,
                  tooltip: 'Open centered Lightbox',
                  size: 13,
                  padding: const EdgeInsets.all(4),
                  onPressed: widget.onOpenLightbox,
                ),
              ],
            ],
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: colors.borderSubtle.withValues(alpha: 0.35),
        ),
        Expanded(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_backdrop == ImageStageBackdrop.checker)
                  CustomPaint(painter: _CheckerboardPainter(isDark: context.isDark))
                else
                  ColoredBox(color: stageColor),
                if (isSvg)
                  _buildSvgStage(colors)
                else
                  _buildRasterStage(colors),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSvgStage(PolyglotColors colors) {
    final svg = widget.svgText;
    if (svg == null || svg.trim().isEmpty) {
      return Center(
        child: Text(
          'Empty SVG source.',
          style: PolyglotTypography.uiLabel(colors.textMuted, size: 12),
        ),
      );
    }
    final viewBox = RegExp(
      r'viewBox="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(svg)?.group(1);

    return Column(
      children: [
        Expanded(
          child: InteractiveViewer(
            minScale: 0.4,
            maxScale: 10.0,
            child: Center(
              child: RotatedBox(
                quarterTurns: _quarterTurns,
                child: SvgPicture.string(
                  svg,
                  width: 96 * _svgScale,
                  height: 96 * _svgScale,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
        if (viewBox != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: colors.bgSubtle.withValues(alpha: 0.85),
            child: Text(
              'viewBox "$viewBox" · ${(_svgScale * 100).round()}%',
              textAlign: TextAlign.center,
              style: PolyglotTypography.mono(colors.textMuted, size: 10.5),
            ),
          ),
      ],
    );
  }

  Widget _buildRasterStage(PolyglotColors colors) {
    ImageProvider? provider;
    if (widget.bytes != null) {
      provider = MemoryImage(widget.bytes!);
    } else if (widget.filePath != null && File(widget.filePath!).existsSync()) {
      provider = FileImage(File(widget.filePath!));
    }
    if (provider == null) {
      return Center(
        child: Text(
          'Unable to decode image.',
          style: PolyglotTypography.uiLabel(colors.textMuted, size: 12),
        ),
      );
    }

    return PhotoView(
      imageProvider: provider,
      controller: _photoController,
      backgroundDecoration: const BoxDecoration(color: Colors.transparent),
      minScale: const PhotoViewScale.value(0.25),
      maxScale: const PhotoViewScale.value(8.0),
      enableRotation: true,
    );
  }
}

final class _StageControlPill extends StatelessWidget {
  const _StageControlPill({
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: tooltip,
      child: PolyglotChip(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        borderRadius: 5,
        backgroundColor: colors.bgHover,
        child: Text(
          label,
          style: PolyglotTypography.monoBadge(colors.textPrimary, size: 10.5),
        ),
      ),
    );
  }
}

final class _BackdropChip extends StatelessWidget {
  const _BackdropChip({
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
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? colors.bgAccentSubtle : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: PolyglotTypography.uiLabel(
              selected ? colors.accentPrimary : colors.textMuted,
              size: 10,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

final class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter({required this.isDark});
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 12.0;
    final a = Paint()
      ..color = isDark ? const Color(0xFF1A1E28) : const Color(0xFFEDE9E1);
    final b = Paint()
      ..color = isDark ? const Color(0xFF232836) : const Color(0xFFE0DAD0);
    for (double y = 0; y < size.height; y += cell) {
      for (double x = 0; x < size.width; x += cell) {
        final odd = (((x ~/ cell) + (y ~/ cell)) & 1) == 1;
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), odd ? b : a);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckerboardPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
