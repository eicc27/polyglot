import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:photo_zoom/photo_zoom.dart';

import '../../../infra/desktop_window.dart';
import '../../../services/app_settings.dart';
import '../../design/polyglot_icons.dart';
import '../../design/polyglot_theme.dart';
import '../../design/primitives.dart';

/// Single gallery item rendered inside [ImageLightboxDialog].
@immutable
final class LightboxImageItem {
  const LightboxImageItem({
    required this.displayName,
    this.path,
    this.bytes,
    this.url,
  });

  final String displayName;
  final String? path;
  final Uint8List? bytes;
  final String? url;

  bool get isSvg =>
      displayName.toLowerCase().endsWith('.svg') ||
      (path?.toLowerCase().endsWith('.svg') ?? false);
}

/// Centered Aerospace Lightbox modal (`900×600` responsive) matching Figma
/// `05A`, powered by `photo_zoom 1.2.4` with cursor-anchored desktop wheel
/// zoom, zoom/fit/rotate toolbar, keyboard navigation (`← / → / + / - / 0 / Esc`),
/// and a multi-attachment thumbnail filmstrip.
final class ImageLightboxDialog extends StatefulWidget {
  const ImageLightboxDialog({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.workspacePath,
    this.settings,
  });

  final List<LightboxImageItem> items;
  final int initialIndex;
  final String? workspacePath;
  final AppSettings? settings;

  static Future<void> show(
    BuildContext context, {
    required List<LightboxImageItem> items,
    int initialIndex = 0,
    String? workspacePath,
    AppSettings? settings,
  }) {
    if (items.isEmpty) return Future<void>.value();
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close image lightbox',
      barrierColor: Colors.black.withValues(alpha: 0.68),
      transitionDuration: PolyglotMotion.fast(context),
      pageBuilder: (_, _, _) => ImageLightboxDialog(
        items: items,
        initialIndex: initialIndex.clamp(0, items.length - 1),
        workspacePath: workspacePath,
        settings: settings,
      ),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: PolyglotMotion.easeOut,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<ImageLightboxDialog> createState() => _ImageLightboxDialogState();
}

final class _ImageLightboxDialogState extends State<ImageLightboxDialog> {
  late int _index;
  final PhotoViewController _photoController = PhotoViewController();
  int _quarterTurns = 0;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.items.length - 1);
  }

  @override
  void dispose() {
    _photoController.dispose();
    super.dispose();
  }

  LightboxImageItem get _current => widget.items[_index];

  void _selectIndex(int next) {
    final clamped = next.clamp(0, widget.items.length - 1);
    if (clamped == _index) return;
    _photoController.reset();
    setState(() {
      _index = clamped;
      _quarterTurns = 0;
    });
  }

  void _zoomBy(double factor) {
    final cur = _photoController.scale ?? 1.0;
    _photoController.scale = (cur * factor).clamp(0.01, 256.0);
  }

  void _resetFit() {
    _photoController.reset();
    setState(() => _quarterTurns = 0);
  }

  void _rotate() {
    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
    _photoController.rotation = _quarterTurns * (math.pi / 2);
  }

  Widget _buildErrorFallback(
    PolyglotColors colors, {
    String message = 'Unable to decode image.',
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.broken_image_outlined,
            size: 26,
            color: colors.textMuted,
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: PolyglotTypography.uiLabel(colors.textMuted, size: 12.5),
          ),
        ],
      ),
    ),
  );

  Widget? _svgWidgetFor(
    LightboxImageItem item,
    PolyglotColors colors, {
    required Widget fallback,
  }) {
    if (item.bytes != null && item.bytes!.isNotEmpty) {
      return SvgPicture.memory(
        item.bytes!,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    if (item.path != null && File(item.path!).existsSync()) {
      return SvgPicture.file(
        File(item.path!),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return null;
  }

  ImageProvider? _providerFor(LightboxImageItem item) {
    if (item.bytes != null) return MemoryImage(item.bytes!);
    if (item.url != null &&
        (item.url!.startsWith('http://') || item.url!.startsWith('https://'))) {
      return NetworkImage(item.url!);
    }
    if (item.path != null && File(item.path!).existsSync()) {
      return FileImage(File(item.path!));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasMultiple = widget.items.length > 1;
    final current = _current;
    final provider = current.isSvg ? null : _providerFor(current);
    final svgWidget = current.isSvg
        ? _svgWidgetFor(
            current,
            colors,
            fallback: _buildErrorFallback(
              colors,
              message: 'Unable to render SVG.',
            ),
          )
        : null;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (_index > 0) _selectIndex(_index - 1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (_index < widget.items.length - 1) _selectIndex(_index + 1);
        },
        const SingleActivator(LogicalKeyboardKey.equal): () => _zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.equal, shift: true): () =>
            _zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.numpadAdd): () =>
            _zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.minus): () => _zoomBy(0.8),
        const SingleActivator(LogicalKeyboardKey.numpadSubtract): () =>
            _zoomBy(0.8),
        const SingleActivator(LogicalKeyboardKey.digit0): _resetFit,
        const SingleActivator(LogicalKeyboardKey.numpad0): _resetFit,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920, maxHeight: 640),
            child: Container(
              decoration: BoxDecoration(
                color: colors.bgElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.borderStrong),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    offset: const Offset(0, 22),
                    blurRadius: 48,
                    spreadRadius: -8,
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top control bar
                  Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    color: colors.bgSubtle,
                    child: Row(
                      children: [
                        Icon(
                          Icons.image_outlined,
                          size: 14,
                          color: colors.accentPrimary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            current.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PolyglotTypography.monoBadge(
                              colors.textPrimary,
                              size: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _LightboxBtn(label: '−', onTap: () => _zoomBy(0.8)),
                        const SizedBox(width: 4),
                        ValueListenableBuilder<PhotoViewControllerValue>(
                          valueListenable: _photoController,
                          builder: (_, val, _) => SizedBox(
                            width: 46,
                            child: Text(
                              '${((val.scale ?? 1.0) * 100).round()}%',
                              textAlign: TextAlign.center,
                              style: PolyglotTypography.monoBadge(
                                colors.textSecondary,
                                size: 11,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        _LightboxBtn(label: '+', onTap: () => _zoomBy(1.25)),
                        const SizedBox(width: 6),
                        _LightboxBtn(label: 'Fit', onTap: _resetFit),
                        const SizedBox(width: 4),
                        PolyglotIconButton(
                          icon: Icons.rotate_right_rounded,
                          tooltip: 'Rotate 90°',
                          size: 14,
                          padding: const EdgeInsets.all(5),
                          onPressed: _rotate,
                        ),
                        if (current.path != null) ...[
                          const SizedBox(width: 6),
                          _LightboxBtn(
                            label: 'Open',
                            onTap: () => unawaited(
                              DesktopWindow.openInDefaultApp(
                                current.path!,
                                workspacePath: widget.workspacePath,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _LightboxBtn(
                            label: 'Reveal',
                            onTap: () => unawaited(
                              DesktopWindow.revealInFileManager(
                                current.path!,
                                workspacePath: widget.workspacePath,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        PolyglotIconButton(
                          icon: PolyglotIcons.close,
                          tooltip: 'Close (Esc)',
                          size: 14,
                          padding: const EdgeInsets.all(5),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: colors.borderSubtle.withValues(alpha: 0.45),
                  ),
                  // Main viewport with prev/next gallery arrows
                  Expanded(
                    child: Container(
                      color: const Color(0xFF0E1117),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (current.isSvg && svgWidget != null)
                            PhotoView.customChild(
                              key: ValueKey<String>(
                                'lb-svg:$_index:${current.displayName}',
                              ),
                              controller: _photoController,
                              backgroundDecoration: const BoxDecoration(
                                color: Colors.transparent,
                              ),
                              minScale: PhotoViewComputedScale.contained * 0.5,
                              maxScale: PhotoViewComputedScale.covered * 4.0,
                              initialScale: PhotoViewComputedScale.contained,
                              enableRotation: true,
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: svgWidget,
                              ),
                            )
                          else if (provider != null)
                            PhotoView(
                              key: ValueKey<String>(
                                'lb:$_index:${current.displayName}',
                              ),
                              imageProvider: provider,
                              controller: _photoController,
                              backgroundDecoration: const BoxDecoration(
                                color: Colors.transparent,
                              ),
                              minScale: PhotoViewComputedScale.contained * 0.5,
                              maxScale: PhotoViewComputedScale.covered * 4.0,
                              initialScale: PhotoViewComputedScale.contained,
                              enableRotation: true,
                              errorBuilder: (_, _, _) =>
                                  _buildErrorFallback(colors),
                            )
                          else
                            _buildErrorFallback(
                              colors,
                              message: 'Image preview unavailable.',
                            ),
                          if (hasMultiple && _index > 0)
                            Positioned(
                              left: 14,
                              top: 0,
                              bottom: 0,
                              child: Center(
                                child: _NavArrowButton(
                                  icon: Icons.chevron_left_rounded,
                                  onTap: () => _selectIndex(_index - 1),
                                ),
                              ),
                            ),
                          if (hasMultiple && _index < widget.items.length - 1)
                            Positioned(
                              right: 14,
                              top: 0,
                              bottom: 0,
                              child: Center(
                                child: _NavArrowButton(
                                  icon: Icons.chevron_right_rounded,
                                  onTap: () => _selectIndex(_index + 1),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // Bottom thumbnail filmstrip (for 2+ images)
                  if (hasMultiple) ...[
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: colors.borderSubtle.withValues(alpha: 0.45),
                    ),
                    Container(
                      height: 60,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      color: colors.bgSubtle,
                      child: Row(
                        children: [
                          Text(
                            '${_index + 1} of ${widget.items.length}',
                            style: PolyglotTypography.monoBadge(
                              colors.textMuted,
                              size: 11,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: widget.items.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (_, i) {
                                final item = widget.items[i];
                                final selected = i == _index;
                                final thumbProvider =
                                    item.isSvg ? null : _providerFor(item);
                                final extFallback = Center(
                                  child: Text(
                                    p
                                        .extension(item.displayName)
                                        .replaceFirst('.', '')
                                        .toUpperCase(),
                                    style: PolyglotTypography.monoBadge(
                                      colors.textMuted,
                                      size: 9.5,
                                    ),
                                  ),
                                );
                                final svgThumb = item.isSvg
                                    ? _svgWidgetFor(
                                        item,
                                        colors,
                                        fallback: extFallback,
                                      )
                                    : null;
                                return MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    onTap: () => _selectIndex(i),
                                    child: Container(
                                      width: 56,
                                      decoration: BoxDecoration(
                                        color: colors.bgCanvas,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: selected
                                              ? colors.accentPrimary
                                              : colors.borderSubtle,
                                          width: selected ? 1.8 : 1,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: svgThumb != null
                                          ? Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: svgThumb,
                                            )
                                          : thumbProvider != null
                                          ? Image(
                                              image: thumbProvider,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => Center(
                                                child: Icon(
                                                  Icons.broken_image_outlined,
                                                  size: 16,
                                                  color: colors.textMuted,
                                                ),
                                              ),
                                            )
                                          : extFallback,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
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
}

final class _LightboxBtn extends StatelessWidget {
  const _LightboxBtn({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PolyglotChip(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      borderRadius: 6,
      backgroundColor: colors.bgHover,
      child: Text(
        label,
        style: PolyglotTypography.uiLabel(colors.textPrimary, size: 11),
      ),
    );
  }
}

final class _NavArrowButton extends StatelessWidget {
  const _NavArrowButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Icon(icon, size: 20, color: Colors.white),
      ),
    ),
  );
}
