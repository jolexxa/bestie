import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/display/display_map.dart';
import 'package:best_text/src/display/line_motion.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;
import 'package:test/test.dart';

void main() {
  const text = 'hello wide\nab\n界界界';
  final map = DisplayMap(widthOf: UnicodeWidth.graphemeWidth, width: 6)
    ..update(text);
  final motion = LineMotion(map);
  EditorDocument at(int offset) =>
      EditorDocument(text: text, selection: Selection.cursor(offset));

  Selection selectionAfter(OpResult result) => switch (result) {
    Moved(:final selection) => selection,
    Edited() || Unchanged() => throw StateError('expected a move'),
  };

  group('LineMotion', () {
    test('moves down keeping the target column', () {
      final moved = motion.moveByRows(at(3), 1, targetColumn: 3, extend: false);
      expect(selectionAfter(moved), Selection.cursor(9));
      final shorter = motion.moveByRows(
        at(9),
        1,
        targetColumn: 3,
        extend: false,
      );
      expect(selectionAfter(shorter), Selection.cursor(13));
      final wide = motion.moveByRows(at(13), 1, targetColumn: 3, extend: false);
      expect(selectionAfter(wide), Selection.cursor(15));
    });

    test('moves up and extends', () {
      final moved = motion.moveByRows(
        at(14),
        -1,
        targetColumn: 1,
        extend: true,
      );
      expect(
        selectionAfter(moved).main,
        const SelectionRange(anchor: 14, head: 12),
      );
    });

    test('stops at the first and last rows', () {
      expect(
        motion.moveByRows(at(0), -1, targetColumn: 0, extend: false),
        isA<Unchanged>(),
      );
      expect(
        motion.moveByRows(at(15), 1, targetColumn: 0, extend: false),
        isA<Unchanged>(),
      );
      expect(
        selectionAfter(
          motion.moveByRows(at(0), 99, targetColumn: 0, extend: false),
        ),
        Selection.cursor(14),
      );
    });

    test('moves to the edges of the visual row', () {
      expect(
        selectionAfter(
          motion.moveToLineEdge(at(7), Direction.backward, extend: false),
        ),
        Selection.cursor(6),
      );
      expect(
        selectionAfter(
          motion.moveToLineEdge(at(7), Direction.forward, extend: false),
        ),
        Selection.cursor(10),
      );
      expect(
        selectionAfter(
          motion.moveToLineEdge(at(7), Direction.forward, extend: true),
        ).main,
        const SelectionRange(anchor: 7, head: 10),
      );
      expect(
        motion.moveToLineEdge(at(6), Direction.backward, extend: false),
        isA<Unchanged>(),
      );
    });
  });
}
