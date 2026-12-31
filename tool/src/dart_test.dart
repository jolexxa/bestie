import 'dart:convert';
import 'dart:io';

// Concurrent Dart invocations can read a partially written native asset
// manifest or inspect a macOS library while it is still being copied.
// https://github.com/dart-lang/sdk/issues/60489
const _assetFailures = [
  'File not formatted as yaml',
  'parseOtoolArchitectureSections (package:dartdev/src/native_assets_macos.dart:',
];

const _attempts = 3;

/// Runs `dart test` with [arguments] in [workingDirectory], retrying known
/// transient failures during native asset setup.
Future<int> runDartTest(
  List<String> arguments, {
  required String workingDirectory,
}) async {
  for (var attempt = 1; ; attempt++) {
    final run = await _runOnce(arguments, workingDirectory);
    if (run.exitCode == 0 || !run.assetFailure || attempt == _attempts) {
      return run.exitCode;
    }
    stderr.writeln(
      'Native asset setup failed. Retrying dart test ($attempt/$_attempts)',
    );
  }
}

Future<_TestRun> _runOnce(
  List<String> arguments,
  String workingDirectory,
) async {
  final process = await Process.start('dart', [
    'test',
    ...arguments,
  ], workingDirectory: workingDirectory);
  final hits = await Future.wait([
    _forward(process.stdout, stdout),
    _forward(process.stderr, stderr),
  ]);
  return _TestRun(await process.exitCode, assetFailure: hits.contains(true));
}

Future<bool> _forward(Stream<List<int>> from, IOSink to) async {
  var hit = false;
  final lines = from
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());
  await for (final line in lines) {
    to.writeln(line);
    hit = hit || _assetFailures.any(line.contains);
  }
  return hit;
}

class _TestRun {
  const _TestRun(this.exitCode, {required this.assetFailure});

  final int exitCode;

  final bool assetFailure;
}
