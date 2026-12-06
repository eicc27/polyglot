import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../../../../infra/file_preview_loader.dart';
import '../../../design/polyglot_icons.dart';
import '../../../design/polyglot_theme.dart';
import '../../../design/primitives.dart';
import '../../review/diff_view.dart';
import '../code_highlight_bridge.dart';
import '../preview_plugin.dart';

/// Text Viewer, Code Editor (`re_editor 0.10.0` + `re_highlight`) and Diff
/// (`diff_view 0.4.0`) plugin for Polyglot's Preview Plugin Hub.
///
/// Customizable Aerospace wrapper exposing:
/// - Line-number gutters + code folding + `#Lstart-Lend` target line focus rail
/// - Live editing with dirty tracking, `Ctrl/Cmd+S` save to disk, and Revert
/// - Built-in Find & Replace bar (`Ctrl/Cmd+F`)
/// - Instant `Code | Diff` switch comparing working text against git HEAD or
///   an explicit diff baseline
final class CodeDiffPreviewPlugin extends FilePreviewPlugin {
  const CodeDiffPreviewPlugin();

  static const String pluginId = 'code-editor';

  @override
  String get id => pluginId;

  @override
  String get displayName => 'Code & Diff';

  @override
  IconData get icon => PolyglotIcons.file;

  @override
  bool get supportsEdit => true;

  @override
  bool get supportsDiff => true;

  @override
  int matchPriority(FilePreviewDescriptor file) {
    if (file.isBinary) return 0;
    if (file.isMarkdown || file.isSvg) return 50; // Secondary preset (Code view)
    return 95;
  }

  @override
  Widget buildView(BuildContext context, PreviewPluginContext pluginContext) =>
      _CodeDiffPreviewView(
        key: ValueKey<String>(
          'code-diff:${pluginContext.request.path}:${pluginContext.request.startLine}',
        ),
        pluginContext: pluginContext,
      );
}

final class _CodeDiffPreviewView extends StatefulWidget {
  const _CodeDiffPreviewView({super.key, required this.pluginContext});

  final PreviewPluginContext pluginContext;

  @override
  State<_CodeDiffPreviewView> createState() => _CodeDiffPreviewViewState();
}

final class _CodeDiffPreviewViewState extends State<_CodeDiffPreviewView> {
  late CodeLineEditingController _codeController;
  late CodeFindController _findController;
  late CodeScrollController _scrollController;
  late String _savedText;
  late bool _diffMode;
  bool _wordWrap = false;
  bool _readOnly = false;
  bool _dirty = false;
  bool _saving = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _savedText = widget.pluginContext.payload.text ?? '';
    _diffMode =
        widget.pluginContext.showDiffMode &&
        widget.pluginContext.payload.diffBaselineText != null;
    _readOnly = widget.pluginContext.payload.truncated;
    _codeController = CodeLineEditingController.fromText(_savedText);
    _findController = CodeFindController(_codeController);
    _scrollController = CodeScrollController(
      verticalScroller: ScrollController(),
      horizontalScroller: ScrollController(),
    );
    _codeController.addListener(_onTextChanged);

    final startLine = widget.pluginContext.request.startLine;
    if (startLine != null && startLine > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _jumpToTargetLine(startLine, widget.pluginContext.request.endLine);
      });
    }
  }

  @override
  void didUpdateWidget(covariant _CodeDiffPreviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pluginContext.showDiffMode !=
            widget.pluginContext.showDiffMode &&
        widget.pluginContext.payload.diffBaselineText != null) {
      _diffMode = widget.pluginContext.showDiffMode;
    }
    final newText = widget.pluginContext.payload.text ?? '';
    if (oldWidget.pluginContext.request.path !=
            widget.pluginContext.request.path ||
        (!_dirty && newText != _savedText)) {
      _savedText = newText;
      _codeController.text = newText;
      _dirty = false;
    }
    if (oldWidget.pluginContext.request.startLine !=
            widget.pluginContext.request.startLine &&
        widget.pluginContext.request.startLine != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _jumpToTargetLine(
            widget.pluginContext.request.startLine!,
            widget.pluginContext.request.endLine,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _codeController.removeListener(_onTextChanged);
    _findController.dispose();
    _codeController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final nextDirty = _codeController.text != _savedText;
    if (nextDirty != _dirty) {
      setState(() {
        _dirty = nextDirty;
        if (nextDirty) _statusMessage = null;
      });
      widget.pluginContext.onDirtyChanged(nextDirty);
    }
  }

  void _jumpToTargetLine(int startLine, int? endLine) {
    final total = _codeController.lineCount;
    if (total == 0) return;
    final startIdx = (startLine - 1).clamp(0, total - 1);
    final endIdx = ((endLine ?? startLine) - 1).clamp(startIdx, total - 1);
    final endLen = _codeController.codeLines[endIdx].length;
    _codeController.selection = CodeLineSelection(
      baseIndex: startIdx,
      baseOffset: 0,
      extentIndex: endIdx,
      extentOffset: endLen,
    );
    _codeController.makeCursorCenterIfInvisible();
  }

  Future<void> _saveFile() async {
    if (_readOnly || !_dirty || _saving) return;
    setState(() => _saving = true);
    try {
      final text = _codeController.text;
      await FilePreviewLoader.saveText(widget.pluginContext.request.path, text);
      if (!mounted) return;
      setState(() {
        _savedText = text;
        _dirty = false;
        _saving = false;
        _statusMessage = 'Saved';
      });
      widget.pluginContext.onDirtyChanged(false);
      widget.pluginContext.onSaved(text);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusMessage = 'Save failed: $e';
      });
    }
  }

  void _revert() {
    _codeController.text = _savedText;
    setState(() {
      _dirty = false;
      _statusMessage = 'Reverted';
    });
    widget.pluginContext.onDirtyChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    final payload = widget.pluginContext.payload;
    final hasBaseline =
        payload.diffBaselineText != null || _dirty;
    final diffOldText = _dirty
        ? _savedText
        : (payload.diffBaselineText ?? _savedText);
    final startLine = widget.pluginContext.request.startLine;
    final endLine = widget.pluginContext.request.endLine ?? startLine;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
            unawaited(_saveFile()),
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () =>
            unawaited(_saveFile()),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _findController.findMode(),
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
            _findController.findMode(),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Slim customizable editor/diff toolbar
          Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
            color: colors.bgSubtle.withValues(alpha: 0.65),
            child: Row(
              children: [
                if (hasBaseline) ...[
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
                        _MiniSeg(
                          label: 'Code',
                          selected: !_diffMode,
                          onTap: () => setState(() => _diffMode = false),
                        ),
                        _MiniSeg(
                          label: _dirty ? 'Unsaved diff' : 'Diff',
                          selected: _diffMode,
                          onTap: () => setState(() => _diffMode = true),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (!_diffMode) ...[
                  PolyglotIconButton(
                    icon: PolyglotIcons.search,
                    tooltip: 'Find in file (Ctrl+F)',
                    size: 13,
                    padding: const EdgeInsets.all(4),
                    onPressed: _findController.findMode,
                  ),
                  PolyglotIconButton(
                    icon: PolyglotIcons.wrapText,
                    tooltip: _wordWrap ? 'Disable word wrap' : 'Enable word wrap',
                    size: 13,
                    padding: const EdgeInsets.all(4),
                    color: _wordWrap ? colors.accentPrimary : null,
                    onPressed: () => setState(() => _wordWrap = !_wordWrap),
                  ),
                ],
                const Spacer(),
                if (_statusMessage != null) ...[
                  Text(
                    _statusMessage!,
                    style: PolyglotTypography.monoBadge(
                      colors.statusOk,
                      size: 10.5,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (_dirty) ...[
                  PolyglotChip(
                    onTap: _revert,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    borderRadius: 5,
                    backgroundColor: colors.bgHover,
                    child: Text(
                      'Revert',
                      style: PolyglotTypography.uiLabel(
                        colors.textSecondary,
                        size: 10.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  PolyglotChip(
                    onTap: _saving ? null : () => unawaited(_saveFile()),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    borderRadius: 5,
                    backgroundColor: colors.accentPrimary,
                    child: Text(
                      _saving ? 'Saving…' : 'Save',
                      style: PolyglotTypography.uiLabel(
                        Colors.white,
                        size: 10.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ] else if (payload.truncated)
                  Text(
                    'Truncated >2 MB · Read-only',
                    style: PolyglotTypography.monoBadge(
                      colors.textMuted,
                      size: 10,
                      weight: FontWeight.w400,
                    ),
                  )
                else
                  Text(
                    _readOnly ? 'Read-only' : 'Editable',
                    style: PolyglotTypography.monoBadge(
                      colors.textMuted,
                      size: 10,
                      weight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: colors.borderSubtle.withValues(alpha: 0.35),
          ),
          Expanded(
            child: _diffMode
                ? PolyglotDiffView(
                    displayPath: payload.descriptor.displayName,
                    oldText: diffOldText,
                    newText: _codeController.text,
                    showHeader: true,
                    expandViewport: true,
                    borderless: true,
                  )
                : CodeEditor(
                    controller: _codeController,
                    scrollController: _scrollController,
                    findController: _findController,
                    autofocus: false,
                    readOnly: _readOnly,
                    wordWrap: _wordWrap,
                    padding: const EdgeInsets.only(
                      left: 0,
                      right: 8,
                      top: 8,
                      bottom: 8,
                    ),
                    style: CodeEditorStyle(
                      fontFamily: 'JetBrainsMono',
                      fontSize: 12.0,
                      fontHeight: 1.55,
                      textColor: colors.textPrimary,
                      backgroundColor: colors.bgCanvas,
                      cursorColor: colors.accentPrimary,
                      selectionColor: colors.accentPrimary.withValues(
                        alpha: isDark ? 0.28 : 0.20,
                      ),
                      highlightColor: colors.accentPrimary.withValues(
                        alpha: isDark ? 0.16 : 0.12,
                      ),
                      codeTheme: PolyglotCodeHighlight.editorTheme(
                        colors: colors,
                        isDark: isDark,
                        languageHint: payload.descriptor.displayName,
                      ),
                    ),
                    indicatorBuilder:
                        (context, editingController, chunkController, notifier) {
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _TargetRangeGutter(
                                controller: editingController,
                                notifier: notifier,
                                startLine: startLine,
                                endLine: endLine,
                              ),
                              DefaultCodeChunkIndicator(
                                width: 16,
                                controller: chunkController,
                                notifier: notifier,
                              ),
                            ],
                          );
                        },
                    findBuilder: (context, controller, readOnly) =>
                        _PolyglotFindBar(
                          controller: controller,
                          readOnly: readOnly,
                        ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Custom `re_editor` line-number gutter with a seamless continuous accent rail
/// and warm range band whenever a `#Lstart-Lend` target range is active.
final class _TargetRangeGutter extends LeafRenderObjectWidget {
  const _TargetRangeGutter({
    required this.controller,
    required this.notifier,
    this.startLine,
    this.endLine,
  });

  final CodeLineEditingController controller;
  final CodeIndicatorValueNotifier notifier;
  final int? startLine;
  final int? endLine;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDark;
    return _PolyglotRangeGutterRenderObject(
      controller: controller,
      notifier: notifier,
      textStyle: PolyglotTypography.mono(
        colors.textMuted.withValues(alpha: 0.7),
        size: 11,
      ),
      focusedTextStyle: PolyglotTypography.mono(
        colors.accentPrimary,
        size: 11,
        weight: FontWeight.w600,
      ),
      railColor: colors.accentPrimary,
      rangeTintColor: colors.accentPrimary.withValues(
        alpha: isDark ? 0.14 : 0.08,
      ),
      startLine: startLine,
      endLine: endLine,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _PolyglotRangeGutterRenderObject renderObject,
  ) {
    final colors = context.colors;
    final isDark = context.isDark;
    renderObject
      ..controller = controller
      ..notifier = notifier
      ..textStyle = PolyglotTypography.mono(
        colors.textMuted.withValues(alpha: 0.7),
        size: 11,
      )
      ..focusedTextStyle = PolyglotTypography.mono(
        colors.accentPrimary,
        size: 11,
        weight: FontWeight.w600,
      )
      ..railColor = colors.accentPrimary
      ..rangeTintColor = colors.accentPrimary.withValues(
        alpha: isDark ? 0.14 : 0.08,
      )
      ..startLine = startLine
      ..endLine = endLine;
  }
}

final class _PolyglotRangeGutterRenderObject extends RenderBox {
  _PolyglotRangeGutterRenderObject({
    required CodeLineEditingController controller,
    required this._notifier,
    required this._textStyle,
    required this._focusedTextStyle,
    required this._railColor,
    required this._rangeTintColor,
    this.startLine,
    this.endLine,
  }) : _controller = controller,
       _allLineCount = controller.lineCount,
       _textPainter = TextPainter(textDirection: TextDirection.ltr);

  static const double _leftRailWidth = 3.0;
  static const double _leftPad = 10.0;
  static const double _rightPad = 8.0;
  static const int _minDigits = 3;

  CodeLineEditingController _controller;
  CodeIndicatorValueNotifier _notifier;
  TextStyle _textStyle;
  TextStyle _focusedTextStyle;
  Color _railColor;
  Color _rangeTintColor;
  int? startLine;
  int? endLine;
  int _allLineCount;
  final TextPainter _textPainter;

  set controller(CodeLineEditingController value) {
    if (_controller == value) return;
    if (attached) _controller.removeListener(_onCodeChanged);
    _controller = value;
    if (attached) _controller.addListener(_onCodeChanged);
    _onCodeChanged();
  }

  set notifier(CodeIndicatorValueNotifier value) {
    if (_notifier == value) return;
    if (attached) _notifier.removeListener(markNeedsPaint);
    _notifier = value;
    if (attached) _notifier.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set textStyle(TextStyle value) {
    if (_textStyle == value) return;
    _textStyle = value;
    markNeedsLayout();
  }

  set focusedTextStyle(TextStyle value) {
    if (_focusedTextStyle == value) return;
    _focusedTextStyle = value;
    markNeedsPaint();
  }

  set railColor(Color value) {
    if (_railColor == value) return;
    _railColor = value;
    markNeedsPaint();
  }

  set rangeTintColor(Color value) {
    if (_rangeTintColor == value) return;
    _rangeTintColor = value;
    markNeedsPaint();
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      final local = globalToLocal(event.position);
      final value = _notifier.value;
      if (value != null) {
        for (final paragraph in value.paragraphs) {
          final top = paragraph.offset.dy;
          final bottom = top + paragraph.height;
          if (local.dy >= top && local.dy <= bottom) {
            _controller.selectLine(paragraph.index);
            break;
          }
        }
      }
    }
    super.handleEvent(event, entry);
  }

  @override
  void attach(PipelineOwner owner) {
    _controller.addListener(_onCodeChanged);
    _notifier.addListener(markNeedsPaint);
    super.attach(owner);
  }

  @override
  void detach() {
    _controller.removeListener(_onCodeChanged);
    _notifier.removeListener(markNeedsPaint);
    super.detach();
  }

  void _onCodeChanged() {
    if (!attached) return;
    final nextCount = _controller.lineCount;
    final prevDigits = math.max(_minDigits, _allLineCount.toString().length);
    final nextDigits = math.max(_minDigits, nextCount.toString().length);
    _allLineCount = nextCount;
    if (prevDigits != nextDigits) {
      markNeedsLayout();
    } else {
      markNeedsPaint();
    }
  }

  @override
  void performLayout() {
    final digits = math.max(_minDigits, _allLineCount.toString().length);
    _textPainter.text = TextSpan(text: '0' * digits, style: _textStyle);
    _textPainter.layout();
    size = Size(
      _leftPad + _textPainter.width + _rightPad,
      constraints.maxHeight,
    );
  }

  bool _isInTargetRange(int oneBasedLine) {
    final s = startLine;
    if (s == null) return false;
    final e = endLine ?? s;
    return oneBasedLine >= s && oneBasedLine <= e;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final value = _notifier.value;
    if (value == null || value.paragraphs.isEmpty) return;

    final canvas = context.canvas;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(offset.dx, offset.dy, size.width, size.height));

    final railPaint = Paint()..color = _railColor;
    final tintPaint = Paint()..color = _rangeTintColor;

    var firstLineIndex = _controller.index2lineIndex(
      value.paragraphs.first.index,
    );
    double? rangeTop;
    double? rangeBottom;

    for (final paragraph in value.paragraphs) {
      final lineNo = firstLineIndex + 1;
      final inRange = _isInTargetRange(lineNo);
      final lineTop = offset.dy + paragraph.offset.dy;
      final lineBottom = lineTop + paragraph.height;

      if (inRange) {
        rangeTop ??= lineTop;
        rangeBottom = lineBottom;
      }

      final isFocused = inRange || paragraph.index == value.focusedIndex;
      _textPainter.text = TextSpan(
        text: '$lineNo',
        style: isFocused ? _focusedTextStyle : _textStyle,
      );
      _textPainter.layout();
      final textY =
          lineTop + ((paragraph.preferredLineHeight - _textPainter.height) / 2);
      _textPainter.paint(
        canvas,
        Offset(
          offset.dx + size.width - _rightPad - _textPainter.width,
          math.max(lineTop, textY),
        ),
      );
      firstLineIndex += _controller.codeLines[paragraph.index].lineCount;
    }

    // Paint one continuous seamless range wash + left accent rail across the
    // entire visible portion of startLine..endLine (zero seams between lines).
    if (rangeTop != null && rangeBottom != null && rangeBottom > rangeTop) {
      canvas.drawRect(
        Rect.fromLTRB(
          offset.dx,
          rangeTop,
          offset.dx + size.width,
          rangeBottom,
        ),
        tintPaint,
      );
      canvas.drawRect(
        Rect.fromLTRB(
          offset.dx,
          rangeTop,
          offset.dx + _leftRailWidth,
          rangeBottom,
        ),
        railPaint,
      );
    }

    canvas.restore();
  }
}

final class _PolyglotFindBar extends StatelessWidget
    implements PreferredSizeWidget {
  const _PolyglotFindBar({required this.controller, required this.readOnly});

  final CodeFindController controller;
  final bool readOnly;

  @override
  Size get preferredSize =>
      Size(double.infinity, controller.value == null ? 0 : 40);

  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    if (value == null) return const SizedBox.shrink();
    final colors = context.colors;
    final matchCount = value.result?.matches.length ?? 0;
    final currentIdx = value.result != null && matchCount > 0
        ? value.result!.index + 1
        : 0;

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        border: Border(bottom: BorderSide(color: colors.borderSubtle)),
      ),
      child: Row(
        children: [
          Icon(PolyglotIcons.search, size: 13, color: colors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller.findInputController,
              focusNode: controller.findInputFocusNode,
              style: PolyglotTypography.mono(colors.textPrimary, size: 11.5),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'Find in file…',
                hintStyle: PolyglotTypography.mono(
                  colors.textMuted,
                  size: 11.5,
                ),
              ),
            ),
          ),
          Text(
            matchCount > 0 ? '$currentIdx/$matchCount' : '0/0',
            style: PolyglotTypography.monoBadge(
              colors.textMuted,
              size: 10.5,
              weight: FontWeight.w400,
            ),
          ),
          const SizedBox(width: 6),
          PolyglotIconButton(
            icon: PolyglotIcons.chevronUp,
            tooltip: 'Previous match',
            size: 13,
            padding: const EdgeInsets.all(4),
            onPressed: controller.previousMatch,
          ),
          PolyglotIconButton(
            icon: PolyglotIcons.chevronDown,
            tooltip: 'Next match',
            size: 13,
            padding: const EdgeInsets.all(4),
            onPressed: controller.nextMatch,
          ),
          PolyglotIconButton(
            icon: PolyglotIcons.close,
            tooltip: 'Close find',
            size: 13,
            padding: const EdgeInsets.all(4),
            onPressed: controller.close,
          ),
        ],
      ),
    );
  }
}

final class _MiniSeg extends StatelessWidget {
  const _MiniSeg({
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
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? colors.bgAccentSubtle : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: PolyglotTypography.uiLabel(
              selected ? colors.accentPrimary : colors.textMuted,
              size: 10.5,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
