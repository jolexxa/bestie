import 'dart:io';

import 'package:nocterm/nocterm.dart';

/// Set to `1` in the environment to rewrite every golden a test run reaches:
/// `UPDATE_GOLDENS=1 dart run melos run test --no-select`.
const String updateGoldensVariable = 'UPDATE_GOLDENS';

/// The screen as rows, trailing spaces trimmed, blank rows kept.
String screenText(NoctermTester tester) => tester.terminalState
    .getText()
    .split('\n')
    .map((row) => row.trimRight())
    .join('\n');

/// Thrown when the screen is not what its golden holds.
class GoldenMismatch implements Exception {
  const GoldenMismatch({
    required this.path,
    required this.expected,
    required this.actual,
  });

  final String path;

  /// Empty when the golden file does not exist yet.
  final String expected;

  final String actual;

  @override
  String toString() =>
      'Screen does not match $path. Run with $updateGoldensVariable=1 to '
      'rewrite it.\nExpected:\n$expected\nActual:\n$actual';
}

/// Compares the screen to `test/goldens/<name>.txt` under [root] (the
/// package under test) and throws a [GoldenMismatch] when they differ. With
/// [updateGoldensVariable] set in [environment] it writes the file instead.
Future<void> expectGolden(
  NoctermTester tester,
  String name, {
  Directory? root,
  Map<String, String>? environment,
}) async {
  final file = File(
    '${(root ?? Directory.current).path}/test/goldens/$name.txt',
  );
  final actual = '${screenText(tester)}\n';
  if ((environment ?? Platform.environment)[updateGoldensVariable] == '1') {
    await file.create(recursive: true);
    await file.writeAsString(actual);
    return;
  }
  final expected = file.existsSync() ? await file.readAsString() : '';
  if (expected != actual) {
    throw GoldenMismatch(path: file.path, expected: expected, actual: actual);
  }
}
