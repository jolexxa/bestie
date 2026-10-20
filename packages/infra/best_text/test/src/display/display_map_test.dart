import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/display/display_map.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;
import 'package:test/test.dart';

import '../../support/random_edits.dart';

DisplayMap mapOf(String text, {int? width = 6}) =>
    DisplayMap(widthOf: UnicodeWidth.graphemeWidth, width: width)..update(text);

List<String> rows(DisplayMap map) => [
  for (final line in map.linesInRange(0, map.visualLineCount))
    map.text.substring(line.start, line.end),
];

void main() {
  group('DisplayMap', () {
    test('starts empty with one row', () {
      final map = DisplayMap(widthOf: UnicodeWidth.graphemeWidth, width: 6);
      expect(map.visualLineCount, 1);
      expect(map.text, '');
      expect(map.width, 6);
      expect(map.offsetToCell(0), const EditorCell(row: 0, column: 0));
      expect(map.cellToOffset(const EditorCell(row: 3, column: 3)), 0);
    });

    test('splits paragraphs on newlines and wraps each', () {
      final map = mapOf('hello wide\n\nworld');
      expect(rows(map), ['hello ', 'wide', '', 'world']);
      expect(map.visualLineCount, 4);
    });

    test('maps offsets to cells and back', () {
      final map = mapOf('hello wide\n\nworld');
      expect(map.offsetToCell(0), const EditorCell(row: 0, column: 0));
      expect(map.offsetToCell(5), const EditorCell(row: 0, column: 5));
      expect(map.offsetToCell(6), const EditorCell(row: 1, column: 0));
      expect(map.offsetToCell(10), const EditorCell(row: 1, column: 4));
      expect(map.offsetToCell(11), const EditorCell(row: 2, column: 0));
      expect(map.offsetToCell(12), const EditorCell(row: 3, column: 0));
      expect(map.offsetToCell(17), const EditorCell(row: 3, column: 5));
      for (var offset = 0; offset <= map.text.length; offset++) {
        expect(
          map.cellToOffset(map.offsetToCell(offset)),
          offset,
          reason: '$offset',
        );
      }
    });

    test('rounds a cell inside a wide character to the nearer side', () {
      final map = mapOf('a界b', width: null);
      expect(map.cellToOffset(const EditorCell(row: 0, column: 1)), 1);
      expect(map.cellToOffset(const EditorCell(row: 0, column: 2)), 2);
      expect(map.cellToOffset(const EditorCell(row: 0, column: 9)), 3);
      expect(map.offsetAtColumn(0, 2), 1);
      expect(map.offsetAtColumn(0, 3), 2);
      expect(map.offsetAtColumn(0, 9), 3);
    });

    test('clamps rows to the text', () {
      final map = mapOf('a\nb');
      expect(map.lineAt(9).row, 1);
      expect(map.lineAt(-1).row, 0);
      expect(map.linesInRange(1, 5).length, 1);
    });

    test('never wraps without a width', () {
      final map = mapOf('hello wide world\nx', width: null);
      expect(rows(map), ['hello wide world', 'x']);
    });

    test('rewraps everything when the width changes', () {
      final map = mapOf('hello wide world')..width = 11;
      expect(rows(map), ['hello wide ', 'world']);
      map.width = 11;
      expect(map.visualLineCount, 2);
    });

    test('rewraps only the touched paragraphs through a change set', () {
      final map = mapOf('one\ntwo\nthree');
      final changes = ChangeSet.of(const [Change.insert(4, 'T')], 13);
      map.update(changes.apply(map.text), changes: changes);
      expect(rows(map), ['one', 'Ttwo', 'three']);
      final split = ChangeSet.of(const [Change.insert(2, '\n')], 14);
      map.update(split.apply(map.text), changes: split);
      expect(rows(map), ['on', 'e', 'Ttwo', 'three']);
      final join = ChangeSet.of(const [Change.delete(from: 4, to: 9)], 15);
      map.update(join.apply(map.text), changes: join);
      expect(rows(map), ['on', 'e', 'three']);
      map.update(map.text, changes: join);
      expect(rows(map), ['on', 'e', 'three']);
    });

    test(
      'falls back to a full rewrap for a change set of the wrong length',
      () {
        final map = mapOf('one')
          ..update('one two', changes: ChangeSet.empty(1));
        expect(rows(map), ['one ', 'two']);
      },
    );

    test('incremental updates match a fresh layout on random edits', () {
      final edits = RandomEdits(9);
      for (var round = 0; round < 300; round++) {
        var text = edits.text(maxLength: 24);
        final map = mapOf(text, width: 1 + edits.offset(5));
        for (var step = 0; step < 5; step++) {
          final changes = edits.changeSet(text.length);
          text = changes.apply(text);
          map.update(text, changes: changes);
          final fresh = mapOf(text, width: map.width);
          expect(rows(map), rows(fresh), reason: '"$text" ${map.width}');
          for (var offset = 0; offset <= text.length; offset++) {
            expect(map.offsetToCell(offset), fresh.offsetToCell(offset));
          }
        }
      }
    });
  });
}
