import 'package:best_text/src/core/atomic_ranges.dart';
import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/core/word_rules.dart';
import 'package:test/test.dart';

const text = 'see @file.txt now';
const chip = Span(4, 13);
const ops = EditingOps(
  words: WordRules(WordJump.endOfWord),
  atoms: AtomicRanges([chip]),
);

EditorDocument at(int cursor) =>
    EditorDocument(text: text, selection: Selection.cursor(cursor));

Selection selectionOf(OpResult result) => switch (result) {
  Moved(:final selection) => selection,
  Edited(:final selection) => selection,
  Unchanged() => throw StateError('nothing changed'),
};

void main() {
  group('EditingOps with atoms', () {
    test('a grapheme step crosses the whole chip', () {
      expect(
        selectionOf(
          ops.moveByGrapheme(at(4), Direction.forward, extend: false),
        ),
        Selection.cursor(13),
      );
      expect(
        selectionOf(
          ops.moveByGrapheme(at(13), Direction.backward, extend: false),
        ),
        Selection.cursor(4),
      );
    });

    test('a word step never stops inside the chip', () {
      expect(
        selectionOf(ops.moveByWord(at(0), Direction.forward, extend: false)),
        Selection.cursor(3),
      );
      expect(
        selectionOf(ops.moveByWord(at(3), Direction.forward, extend: false)),
        Selection.cursor(13),
      );
      expect(
        selectionOf(ops.moveByWord(at(17), Direction.backward, extend: true)),
        Selection.single(const SelectionRange(anchor: 17, head: 14)),
      );
    });

    test('a click inside the chip lands on the nearer edge', () {
      expect(
        selectionOf(ops.moveTo(at(0), 5, extend: false)),
        Selection.cursor(4),
      );
      expect(
        selectionOf(ops.moveTo(at(0), 12, extend: false)),
        Selection.cursor(13),
      );
    });

    test('a selection edge inside the chip snaps outward', () {
      expect(
        selectionOf(ops.moveTo(at(0), 8, extend: true)),
        Selection.single(const SelectionRange(anchor: 0, head: 13)),
      );
      expect(
        selectionOf(ops.selectWordAt(at(0), 6)),
        Selection.single(const SelectionRange(anchor: 4, head: 13)),
      );
    });

    test('backspace after the chip and delete before it remove it whole', () {
      final backward = ops.deleteBackward(at(13));
      expect(
        (at(13).apply((backward as Edited).changes) as Applied).document.text,
        'see  now',
      );
      final forward = ops.deleteForward(at(4));
      expect(
        (at(4).apply((forward as Edited).changes) as Applied).document.text,
        'see  now',
      );
    });
  });
}
