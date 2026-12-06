import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:polyglot/infra/desktop_window.dart';
import 'package:polyglot/infra/file_preview_loader.dart';
import 'package:polyglot/services/app_settings.dart';
import 'package:polyglot/ui/design/polyglot_theme.dart';
import 'package:polyglot/ui/features/composer/markdown_text_controller.dart';
import 'package:polyglot/ui/features/preview/default_preview_plugins.dart';
import 'package:polyglot/ui/features/preview/file_preview_pane.dart';
import 'package:polyglot/ui/features/preview/plugins/code_diff_preview_plugin.dart';
import 'package:polyglot/ui/features/preview/plugins/image_media_preview_plugin.dart';
import 'package:polyglot/ui/features/preview/plugins/markdown_preview_plugin.dart';
import 'package:polyglot/ui/features/preview/preview_plugin.dart';
import 'package:polyglot/ui/features/review/diff_view.dart';
import 'package:polyglot/ui/features/transcript/markdown_view.dart';

final class _DummyPdfPlugin extends FilePreviewPlugin {
  const _DummyPdfPlugin();

  @override
  String get id => 'pdf-test';

  @override
  String get displayName => 'PDF';

  @override
  IconData get icon => Icons.picture_as_pdf_outlined;

  @override
  int matchPriority(FilePreviewDescriptor file) =>
      file.mimeType == 'application/pdf' ? 100 : 0;

  @override
  Widget buildView(BuildContext context, PreviewPluginContext pluginContext) =>
      const Text('PDF Plugin');
}

Widget _wrap(Widget child, {bool dark = true}) => MaterialApp(
  theme: buildPolyglotTheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    accentId: 'supernova',
  ),
  home: Scaffold(body: child),
);

void main() {
  group('PreviewPluginRegistry & FilePreviewDescriptor', () {
    test('routes Markdown, Code, SVG, Image and custom plugins by priority', () {
      final registry = PreviewPluginRegistry([
        ...DefaultPreviewPlugins.instance.plugins,
        const _DummyPdfPlugin(),
      ]);

      final mdDesc = FilePreviewDescriptor.fromPath('/repo/README.md');
      final mdPlugins = registry.resolvePlugins(mdDesc);
      expect(mdPlugins.map((e) => e.id).toList(), [
        MarkdownPreviewPlugin.pluginId,
        CodeDiffPreviewPlugin.pluginId,
      ]);

      // Respects user preferredPluginId override
      final mdRawFirst = registry.resolvePlugins(
        mdDesc,
        preferredPluginId: CodeDiffPreviewPlugin.pluginId,
      );
      expect(mdRawFirst.first.id, CodeDiffPreviewPlugin.pluginId);

      // SVG resolves to Visual first, Code & Diff second
      final svgDesc = FilePreviewDescriptor.fromPath('/repo/logo.svg');
      final svgPlugins = registry.resolvePlugins(svgDesc);
      expect(svgPlugins.map((e) => e.id).toList(), [
        ImageMediaPreviewPlugin.pluginId,
        CodeDiffPreviewPlugin.pluginId,
      ]);

      // Raster image resolves to ImageMediaPreviewPlugin only
      final pngDesc = FilePreviewDescriptor.fromPath('/repo/shot.png');
      expect(
        registry.resolvePlugins(pngDesc).map((e) => e.id).toList(),
        [ImageMediaPreviewPlugin.pluginId],
      );

      // Dart code resolves to CodeDiffPreviewPlugin
      final dartDesc = FilePreviewDescriptor.fromPath('/repo/main.dart');
      expect(
        registry.resolvePlugins(dartDesc).map((e) => e.id).toList(),
        [CodeDiffPreviewPlugin.pluginId],
      );

      // Custom plugin plugs in cleanly by MIME type
      final pdfDesc = FilePreviewDescriptor.fromPath('/repo/spec.pdf');
      expect(registry.primaryPlugin(pdfDesc)?.id, 'pdf-test');
    });

    test('FileLinkTarget parses file:// ranges, line colons, and skips http', () {
      expect(FileLinkTarget.parse('https://example.com'), isNull);
      expect(FileLinkTarget.parse('http://localhost:8080'), isNull);

      final range = FileLinkTarget.parse(
        'file:///repo/app/lib/main.dart#L234-L246',
      );
      expect(range, isNotNull);
      expect(range!.startLine, 234);
      expect(range.endLine, 246);
      expect(range.lineRangeLabel, 'L234–246');

      final single = FileLinkTarget.parse('src/app.dart:42');
      expect(single, isNotNull);
      expect(single!.startLine, 42);
      expect(single.lineRangeLabel, 'L42');
    });

    test('AppSettings serializes and restores M4-B preview & editor settings', () {
      const settings = AppSettings(
        openFileLinksInPreview: false,
        defaultMarkdownPreviewPluginId: 'code-editor',
        externalEditorPreset: ExternalEditorPreset.cursor,
        externalEditorCustomCommand: 'my-ed "{file}"',
        showImageThumbnails: false,
      );
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.openFileLinksInPreview, isFalse);
      expect(restored.defaultMarkdownPreviewPluginId, 'code-editor');
      expect(restored.externalEditorPreset, ExternalEditorPreset.cursor);
      expect(restored.externalEditorCustomCommand, 'my-ed "{file}"');
      expect(restored.showImageThumbnails, isFalse);
      expect(
        restored.effectiveExternalEditorCommand,
        'cursor --goto "{file}:{line}"',
      );
    });
  });

  group('MarkdownTextEditingController & MarkdownInputActions', () {
    testWidgets('preserves exact 1:1 UTF-16 character offsets for all syntax', (
      tester,
    ) async {
      const sample =
          '/goal Fix **bold**, *italic*, ~~strike~~, `code`, \$x^2\$, [doc](file:///a.md), @lib/app.dart\n'
          '## 标题 Heading\n'
          '> Quoted note\n'
          '- [ ] Task item\n'
          '```dart\n'
          'void main() {}\n'
          '```';
      final ctrl = MarkdownTextEditingController(text: sample);
      addTearDown(ctrl.dispose);

      late TextSpan built;
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (ctx) {
              built = ctrl.buildTextSpan(context: ctx, withComposing: false);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(built.toPlainText(), sample);
      expect(built.toPlainText().length, sample.length);
    });

    test('wrapSelection toggles bold/code and handleSmartNewline continues lists', () {
      final ctrl = TextEditingController(text: 'hello world');
      addTearDown(ctrl.dispose);
      ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
      MarkdownInputActions.wrapSelection(ctrl, '**', '**');
      expect(ctrl.text, '**hello** world');
      // Calling again toggles markers off
      MarkdownInputActions.wrapSelection(ctrl, '**', '**');
      expect(ctrl.text, 'hello world');

      ctrl.value = const TextEditingValue(
        text: '1. First step',
        selection: TextSelection.collapsed(offset: 13),
      );
      expect(MarkdownInputActions.handleSmartNewline(ctrl), isTrue);
      expect(ctrl.text, '1. First step\n2. ');

      // Pressing Shift+Enter on empty list item exits cleanly
      expect(MarkdownInputActions.handleSmartNewline(ctrl), isTrue);
      expect(ctrl.text, '1. First step\n');
    });
  });

  group('PolyglotMarkdownView & FilePreviewPane & PolyglotDiffView widgets', () {
    testWidgets(
      'PolyglotMarkdownView renders GFM, LaTeX, Mermaid, HTML, code and fires file link tap',
      (tester) async {
        FileLinkTarget? tappedTarget;
        const md = '''
# Architecture Check

See [main.dart](file:///workspace/lib/main.dart#L10-L20) and inline \$E = mc^2\$.

```mermaid
flowchart LR
  A[Link] --> B[Plugin Hub]
```

```dart
final x = 42;
```

<details><summary>Details</summary><p>Rendered HTML block</p></details>
''';
        await tester.pumpWidget(
          _wrap(
            SingleChildScrollView(
              child: PolyglotMarkdownView(
                data: md,
                onOpenFileLink: (t) => tappedTarget = t,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('MERMAID DIAGRAM'), findsOneWidget);
        expect(find.text('dart'), findsOneWidget);
        expect(find.text('main.dart'), findsOneWidget);
        expect(find.text('L10–20'), findsOneWidget);

        await tester.tap(find.text('main.dart'));
        await tester.pump();
        expect(tappedTarget, isNotNull);
        expect(tappedTarget!.startLine, 10);
        expect(tappedTarget!.endLine, 20);
      },
    );

    test('FilePreviewLoader loads and saves real Markdown files on disk', () async {
      final tempDir = await Directory.systemTemp.createTemp('polyglot_m4_io_');
      try {
        final mdFile = File(p.join(tempDir.path, 'notes.md'));
        await mdFile.writeAsString('# Hello Hub\n\nBody text.\n');

        final loaded = await FilePreviewLoader.load(
          mdFile.path,
          workspacePath: tempDir.path,
        );
        expect(loaded.error, isNull);
        expect(loaded.descriptor.displayName, 'notes.md');
        expect(loaded.descriptor.isMarkdown, isTrue);
        expect(loaded.text, contains('# Hello Hub'));

        await FilePreviewLoader.saveText(mdFile.path, '# Updated Hub\n');
        expect(await mdFile.readAsString(), '# Updated Hub\n');
      } finally {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'FilePreviewPane loads Markdown and switches between Rendered and Code & Diff plugins',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            SizedBox(
              width: 480,
              height: 600,
              child: FilePreviewPane(
                request: const FilePreviewRequest(
                  path: '/workspace/docs/notes.md',
                  workspacePath: '/workspace',
                  inlineText: '# Hello Hub\n\nBody text.\n',
                  diffOldText: '# Hello Hub\n\nOld text.\n',
                ),
                onOpenFileLink: (_) {},
                onOpenImageLightbox: (_, {bytes, displayName}) {},
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        expect(find.text('notes.md'), findsOneWidget);
        expect(find.text('Rendered'), findsOneWidget);
        expect(find.text('Code & Diff'), findsOneWidget);

        // Switch plugin from Rendered -> Code & Diff (re_editor cursor timer
        // ticks continuously when editable, so pump fixed frames, not settle).
        await tester.tap(find.text('Code & Diff'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.text('Editable'), findsOneWidget);

        // Unmount CodeEditor cleanly and drain re_editor's 100ms blink timer.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
      },
    );

    testWidgets(
      'PolyglotDiffView uses diff_view 0.4.0 with Unified and Split switching',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            const SizedBox(
              width: 720,
              height: 400,
              child: PolyglotDiffView(
                displayPath: 'lib/app.dart',
                oldText: 'final a = 1;\nfinal b = 2;\n',
                newText: 'final a = 1;\nfinal b = 3;\nfinal c = 4;\n',
                expandViewport: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Unified'), findsOneWidget);
        expect(find.text('Split'), findsOneWidget);
        await tester.tap(find.text('Split'));
        await tester.pumpAndSettle();
        expect(find.text('lib/app.dart'), findsOneWidget);
      },
    );
  });
}
