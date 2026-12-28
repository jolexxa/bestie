@Tags(['integration'])
@TestOn('windows')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:win32_dart/test_support.dart';

void main() {
  test(
    'Windows isolates sessions and recovers abandoned capabilities',
    () async {
      final console = await const RepoConsoleHostLocator().locate();
      if (console == null) {
        markTestSkipped('ConPTY assets unavailable');
        return;
      }
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'test/integration/windows_session_harness.dart',
        console,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('PASS session cleanup'));
    },
  );
}
