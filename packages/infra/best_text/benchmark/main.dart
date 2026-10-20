// Times one case per performance claim in the plan over the fixtures and
// prints a table; `--update` rewrites benchmark/baseline.md so a regression
// shows up as a diff in review.
//
//   dart run benchmark/main.dart [--update]
import 'dart:io';
import 'dart:math' as math;

import 'package:benchmark_harness/benchmark_harness.dart';
import 'package:best_text/best_text.dart';
import 'package:best_text/src/display/display_map.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;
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
  final lines = [
    '| Case | Budget | Mean |',
    '| --- | --- | --- |',
    for (final row in rows) _line(row, micros),
  ];
  return lines.join('\n');
}

String _line(_Row row, String Function(Duration) micros) =>
    '| ${row.name} | ${micros(row.budget)} | ${micros(row.mean)} |';

String _fixture(String name) => File('fixtures/$name').readAsStringSync();

final String _prose = _fixture('prose.md');

final String _tenThousandLines = List.generate(
  10000,
  (index) => 'line $index of a document long enough to matter',
).join('\n');

final String _fiftyThousand = List.generate(
  8000,
  (index) => 'word${index % 97} ',
).join().substring(0, 50000);

/// Replaces the character at [offset] with another, as a keystroke over a
/// selected character does, so the text never grows between runs.
void _retype(DisplayMap map, int offset) {
  final changes = ChangeSet.of(
    [Change(from: offset, to: offset + 1, insert: 'x')],
    map.text.length,
  );
  map.update(
    changes.apply(map.text),
    changes: changes,
    chips: ChipMap([
      for (final override in map.chips.overrides)
        WidthOverride(
          span: override.span.map(changes),
          label: override.label,
          width: override.width,
        ),
    ]),
  );
}

DisplayMap _mapOf(String text, int width) =>
    DisplayMap(widthOf: UnicodeWidth.graphemeWidth, width: width)..update(text);

DisplayMap _proseMap = _mapOf(_prose, 79);
final DisplayMap _longMap = _mapOf(_tenThousandLines, 79);

final String _goSnippet = File('fixtures/detect/go.go').readAsStringSync();

/// About 213 KB of Dart, the size the highlighter was measured on.
final String _bigDart = () {
  final unit = File('fixtures/detect/dart.dart').readAsStringSync();
  final buffer = StringBuffer();
  while (buffer.length < 213 * 1024) {
    buffer.write(unit);
  }
  return buffer.toString();
}();

final String _proseWithTokens = () {
  final words = _prose.split(' ');
  for (
    var index = 0, added = 0;
    index < words.length && added < 20;
    index += 12, added++
  ) {
    words[index] = '@${words[index]}';
  }
  return words.join(' ');
}();

/// prose.md laid out with a hundred pills of ten cells each.
final DisplayMap _chippedMap = () {
  final step = _prose.length ~/ 101;
  final chips = ChipMap([
    for (var index = 0; index < 100; index++)
      WidthOverride(
        span: Span(index * step, index * step + 3),
        label: ' chip ',
        width: 6,
      ),
  ]);
  return _mapOf(_prose, 79)..update(_prose, chips: chips);
}();

final Tokenizer _tokenizer = Tokenizer(const [
  Sigil('@'),
  Sigil('/', firstTokenOnly: true),
]);
final HighlightSource _bigHighlight = HighlightSource(
  grammar: dartLanguage,
  text: _bigDart,
);

final List<_Case> _cases = [
  _Case(
    'Open prose.md, first layout at 80 columns',
    const Duration(milliseconds: 16),
    () {
      _proseMap = _mapOf(_prose, 79);
    },
  ),
  _Case(
    'Keystroke at the end of prose.md',
    const Duration(milliseconds: 1),
    () => _retype(_proseMap, _proseMap.text.length - 1),
  ),
  _Case(
    'Keystroke in the middle of a 10k-line document',
    const Duration(milliseconds: 1),
    () => _retype(_longMap, _longMap.text.length ~/ 2),
  ),
  _Case('Paste 50k characters', const Duration(milliseconds: 50), () {
    final map = _mapOf('', 79);
    final changes = ChangeSet.of([Change.insert(0, _fiftyThousand)], 0);
    map.update(changes.apply(map.text), changes: changes);
  }),
  _Case(
    'Resize 80 to 40 columns on prose.md',
    const Duration(milliseconds: 16),
    () {
      _mapOf(_prose, 79).width = 39;
    },
  ),
  _Case(
    'Scroll one page, 10k-line document',
    const Duration(milliseconds: 1),
    () {
      final map = _longMap;
      final first = math.Random(1).nextInt(map.visualLineCount - 24);
      for (final line in map.linesInRange(first, 24)) {
        map.text.substring(line.start, line.end);
      }
    },
  ),
  _Case(
    'Apply then undo 100 groups of history',
    const Duration(milliseconds: 100),
    () {
      final controller = EditorController(text: _prose);
      for (var group = 0; group < 100; group++) {
        controller.apply(
          ChangeSet.of([Change.insert(group, 'ab')], controller.text.length),
          actor: Actor.user,
          kind: EditKind.other,
        );
      }
      for (var group = 0; group < 100; group++) {
        controller.undo(Actor.user);
      }
    },
  ),
  _Case(
    'Keystroke in prose.md with a hundred chips',
    const Duration(milliseconds: 1),
    () => _retype(_chippedMap, 0),
  ),
  _Case(
    'Tokenize prose.md with twenty @ tokens added',
    const Duration(milliseconds: 1),
    () => _tokenizer.tokenize(_proseWithTokens),
  ),
  _Case(
    'Highlight 213 KB document, full',
    const Duration(milliseconds: 16),
    () => HighlightSource(grammar: dartLanguage, text: _bigDart),
  ),
  _Case(
    'Highlight after a mid-file keystroke',
    const Duration(milliseconds: 1),
    () {
      final middle = _bigDart.length ~/ 2;
      _bigHighlight
        ..update(
          '${_bigDart.substring(0, middle)}x${_bigDart.substring(middle)}',
        )
        ..update(_bigDart);
    },
  ),
  _Case(
    'Detect language of an unfenced paste',
    const Duration(milliseconds: 10),
    () => Detector(allLanguages).detect(_goSnippet),
  ),
  _Case(
    'Map 1,000 anchors through a change set',
    const Duration(milliseconds: 1),
    () {
      final changes = ChangeSet.of(
        [for (var at = 0; at < 2000; at += 20) Change.insert(at, 'xy')],
        2000,
      );
      for (var anchor = 0; anchor < 1000; anchor++) {
        changes.mapPos(anchor * 2, Bias.after);
      }
    },
  ),
];
