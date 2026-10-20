import 'dart:io';

import 'package:best_text/src/decorations/detection.dart';
import 'package:path/path.dart' as path;
import 'package:test/test.dart';
import 'package:val_highlight/languages/all.dart';

/// Every detection fixture, by the grammar name in its file name.
final Map<String, String> _corpus = {
  for (final file in Directory('fixtures/detect').listSync().whereType<File>())
    path.basenameWithoutExtension(file.path): file.readAsStringSync(),
};

/// Streams [text] into a fresh detector in [chunk]-character pieces,
/// completing lines as they arrive, and returns every state seen.
List<DetectionState> _stream(Detector detector, String text, {int chunk = 7}) {
  final states = <DetectionState>[detector.initial];
  final pending = StringBuffer();
  for (var offset = 0; offset < text.length; offset += chunk) {
    pending.write(
      text.substring(offset, (offset + chunk).clamp(0, text.length)),
    );
    final buffered = pending.toString();
    final lastNewline = buffered.lastIndexOf('\n');
    if (lastNewline < 0) continue;
    for (final line in buffered.substring(0, lastNewline).split('\n')) {
      if (states.last case final Scoring scoring) {
        states.add(scoring.completeLine(line));
      }
    }
    pending
      ..clear()
      ..write(buffered.substring(lastNewline + 1));
  }
  if (states.last case final Scoring scoring) states.add(scoring.finish());
  return states;
}

void main() {
  final detector = Detector(allLanguages);

  group('Detector', () {
    for (final MapEntry(key: name, value: text) in _corpus.entries) {
      test('locks on $name and shows nothing wrong before it', () {
        final states = _stream(detector, text);
        final locked = states.whereType<Locked>();
        expect(locked, isNotEmpty, reason: 'never locked');
        expect(locked.first.grammar.name, name);
        expect(states.last, isA<Locked>());
        expect(states.whereType<Plaintext>(), isEmpty);
      });
    }

    test('a shebang locks on the first line', () {
      final state = (detector.initial as Scoring).completeLine(
        '#!/usr/bin/env python3',
      );
      expect(state, isA<Locked>());
      expect((state as Locked).grammar.name, 'python');
    });

    test('an unknown shebang keeps scoring', () {
      final state = (detector.initial as Scoring).completeLine(
        '#!/usr/bin/env cobol',
      );
      expect(state, isA<Scoring>());
      expect((state as Scoring).lines, 1);
    });

    test('prose finishes as plaintext', () {
      expect(detector.detect('hello there\n'), isA<Plaintext>());
      expect((detector.initial as Scoring).finish(), isA<Plaintext>());
    });

    test('detecting all at once scores every line and remembers the text', () {
      final first = detector.detect(_corpus['go']!);
      expect(first, isA<Locked>());
      expect((first as Locked).grammar.name, 'go');
      expect(identical(detector.detect(_corpus['go']!), first), isTrue);
    });

    test('forgets the oldest text past the memo size', () {
      final small = Detector([goLanguage, pythonLanguage]);
      final first = small.detect('package main\n');
      for (var index = 0; index < Detector.memoSize; index++) {
        small.detect('package main // $index\n');
      }
      expect(identical(small.detect('package main\n'), first), isFalse);
    });

    test('the line cap locks the leader and pruning keeps the field small', () {
      final capped = Detector(
        allLanguages,
        rules: const DetectionRules(
          lockScore: 1000,
          lineCap: 4,
          pruneAfterLines: 2,
          keep: 3,
        ),
      );
      var state = capped.initial;
      final lines = _corpus['go']!.split('\n');
      for (var index = 0; index < 3; index++) {
        state = (state as Scoring).completeLine(lines[index]);
        expect(state, isA<Scoring>());
      }
      expect((state as Scoring).candidates.length, 3);
      state = state.completeLine(lines[3]);
      expect(state, isA<Locked>());
    });

    test('invalid tokens count against a candidate', () {
      final only = Detector(
        [jsonLanguage],
        rules: const DetectionRules(lockScore: 1000, invalidPenalty: 100),
      );
      final clean = (only.initial as Scoring).completeLine('{"a": true}');
      expect((clean as Scoring).finish(), isA<Locked>());
      final broken = (only.initial as Scoring).completeLine(r'{"a\q": true}');
      expect((broken as Scoring).finish(), isA<Plaintext>());
    });

    test('a line some grammar reads as a comment scores for no one', () {
      final pair = Detector(
        [ocamlLanguage, dartLanguage],
        rules: const DetectionRules(lockScore: 1000, minimumScore: 1),
      );
      final commented = (pair.initial as Scoring).completeLine(
        '/// Moves the cursor to the start or end of its visual row.',
      );
      expect((commented as Scoring).finish(), isA<Plaintext>());
      final coded = commented.completeLine('  required bool extend,');
      expect(((coded as Scoring).finish() as Locked).grammar, dartLanguage);
    });

    test(
      'a doc-commented Dart method is Dart, not whatever its prose spells',
      () {
        final state = detector.detect(
          '  /// Moves the cursor to the start or end of its visual row.\n'
          '  OpResult moveToLineEdge(\n'
          '    EditorDocument document,\n'
          '    Direction direction, {\n'
          '    required bool extend,\n'
          '  }) {\n'
          '    final line = map.lineOf(document.selection.main.head);\n'
          '    final target = direction == Direction.backward ? a : b;\n'
          '    return _moveHead(document, target, extend: extend);\n'
          '  }\n',
        );
        expect((state as Locked).grammar, dartLanguage);
      },
    );

    test('a lone candidate locks against a runner-up of nothing', () {
      final only = Detector([goLanguage]);
      final state = _stream(only, _corpus['go']!).last;
      expect((state as Locked).grammar, goLanguage);
    });
  });
}
