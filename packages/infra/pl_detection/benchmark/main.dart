// Times detection over the corpus and prints a table; `--update` rewrites
// benchmark/baseline.md so a regression shows up as a diff in review.
//
//   dart run benchmark/main.dart [--update]
import 'dart:io';

import 'package:benchmark_harness/benchmark_harness.dart';
import 'package:pl_detection/pl_detection.dart';
import 'package:val_highlight/languages/all.dart';

Future<void> main(List<String> args) async {
  final update = args.contains('--update');
  final rows = [for (final benchmark in _cases) benchmark.timed()];
  final table = _table(rows);
  stdout.writeln(table);
  if (update) {
    File('benchmark/baseline.md').writeAsStringSync(
      '# Benchmark baseline\n\nJIT on the machine that last ran '
      '`dart run benchmark/main.dart --update`; budgets are for AOT.\n\n'
      '$table\n',
    );
  }
}

/// One timed case with the budget the plan promises, measured by
/// `benchmark_harness` per single run.
final class _Case extends BenchmarkBase {
  _Case(super.name, this.budget, this.body);

  final Duration budget;
  final void Function() body;

  @override
  void run() => body();

  @override
  void exercise() => run();

  _Row timed() => _Row(
    name,
    budget,
    Duration(microseconds: measure().round()),
  );
}

final class _Row {
  const _Row(this.name, this.budget, this.mean);

  final String name;
  final Duration budget;
  final Duration mean;
}

String _table(List<_Row> rows) {
  String micros(Duration duration) =>
      '${(duration.inMicroseconds / 1000).toStringAsFixed(3)} ms';
  return [
    '| Case | Budget | Mean |',
    '| --- | --- | --- |',
    for (final row in rows)
      '| ${row.name} | ${micros(row.budget)} | ${micros(row.mean)} |',
  ].join('\n');
}

final String _goSnippet = File('fixtures/detect/go.go').readAsStringSync();

final String _prose = List.generate(
  60,
  (index) => 'Line $index of a reply that is only words, no code at all.',
).join('\n');

final Detector _detector = Detector(allLanguages);

final List<_Case> _cases = [
  _Case(
    'Detect language of an unfenced paste',
    const Duration(milliseconds: 10),
    () => Detector(allLanguages).detect(_goSnippet),
  ),
  _Case(
    'Scan a streamed fence up to its lock, chunk by chunk',
    const Duration(milliseconds: 10),
    () {
      final detector = Detector(allLanguages);
      for (var end = 24; end < _goSnippet.length; end += 24) {
        detector.scan(_goSnippet.substring(0, end));
      }
    },
  ),
  _Case(
    'Scan a chunk of a locked fence, remembered',
    const Duration(milliseconds: 1),
    () => _detector.scan(_goSnippet),
  ),
  _Case(
    'Scan sixty lines of prose that never lock',
    const Duration(milliseconds: 10),
    () => Detector(allLanguages).scan(_prose),
  ),
];
