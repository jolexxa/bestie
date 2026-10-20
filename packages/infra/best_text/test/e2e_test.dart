@TestOn('!windows')
@Tags(['integration'])
library;

import 'dart:io';

import 'package:test/test.dart';

/// Every scenario the driver replays, by file name.
final List<String> _scenarios = Directory(
  'e2e/scenarios',
).listSync().whereType<File>().map((file) => file.path).toList()..sort();

void main() {
  group('e2e scenarios', () {
    for (final scenario in _scenarios) {
      test(scenario, () async {
        final result = await Process.run(
          Platform.resolvedExecutable,
          ['run', 'e2e/driver.dart', 'script', scenario],
        );
        final combined = '${result.stdout}${result.stderr}';
        expect(result.exitCode, 0, reason: combined);
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  });
}
