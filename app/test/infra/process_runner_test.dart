import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:polyglot/infra/process_runner.dart';

void main() {
  group('IoProcessRunner.findExecutable', () {
    test(
      'on Windows prefers .cmd/.exe over extensionless POSIX shell shims in the same folder',
      () async {
        if (!Platform.isWindows) return;
        final tempDir = await Directory.systemTemp.createTemp(
          'polyglot_win_exec_',
        );
        try {
          // Mirror nodejs layout: both extensionless `npx` bash shim and `npx.cmd`
          File(p.join(tempDir.path, 'fake-npx')).writeAsStringSync(
            '#!/usr/bin/env bash\necho posix\n',
          );
          final cmdFile = File(p.join(tempDir.path, 'fake-npx.cmd'))
            ..writeAsStringSync('@echo off\r\necho win32\r\n');

          const runner = IoProcessRunner();
          final resolved = await runner.findExecutable(
            'fake-npx',
            extraSearchPaths: [tempDir.path],
          );
          expect(resolved, equals(p.normalize(cmdFile.path)));

          // And verify executing the resolved .cmd succeeds via runInShell!
          final output = await runner.run(resolved!, const []);
          expect(output.succeeded, isTrue);
          expect(output.stdout.trim(), equals('win32'));
        } finally {
          await tempDir.delete(recursive: true);
        }
      },
    );
  });
}
