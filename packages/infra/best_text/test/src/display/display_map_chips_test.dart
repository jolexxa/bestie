import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/display/chip_map.dart';
import 'package:best_text/src/display/display_map.dart';
import 'package:best_text/src/display/paragraph_cache.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;
import 'package:test/test.dart';

int width(String grapheme) => UnicodeWidth.graphemeWidth(grapheme);

/// `see @f.txt now` with the token drawn as a nine-cell pill.
const text = 'see @f.txt now';
const pill = WidthOverride(span: Span(4, 10), label: ' 📄 f.txt ', width: 10);
const small = WidthOverride(span: Span(4, 10), label: ' f ', width: 3);

void main() {
  group('DisplayMap with chips', () {
    test('lays a pill out at its own width and never breaks it', () {
      final map = DisplayMap(widthOf: width, width: 8)
        ..update(text, chips: ChipMap(const [pill]));
      expect(map.chips.overrides, [pill]);
      expect(map.visualLineCount, 3);
      expect(map.lineAt(1).start, 4);
      expect(map.lineAt(1).end, 10);
      expect(map.unitsOf(map.lineAt(1)).single, isA<PillUnit>());
    });

    test('maps offsets and cells around a pill', () {
      final map = DisplayMap(widthOf: width)
        ..update(text, chips: ChipMap(const [pill]));
      expect(map.offsetToCell(4), const EditorCell(row: 0, column: 4));
      expect(map.offsetToCell(7), const EditorCell(row: 0, column: 4));
      expect(map.offsetToCell(10), const EditorCell(row: 0, column: 14));
      expect(map.cellToOffset(const EditorCell(row: 0, column: 6)), 4);
      expect(map.cellToOffset(const EditorCell(row: 0, column: 12)), 10);
      expect(map.offsetAtColumn(0, 8), 4);
      expect(map.offsetAtColumn(0, 15), 11);
      expect(map.unitAt(4), isA<PillUnit>());
      expect(map.unitAt(text.length), isNull);
    });

    test('a chip change rewraps only the paragraphs it reaches', () {
      final map = DisplayMap(widthOf: width, width: 8)..update('$text\n$text');
      expect(map.visualLineCount, 6);
      map.update(
        map.text,
        chips: ChipMap(const [
          small,
          WidthOverride(span: Span(19, 25), label: ' f ', width: 3),
        ]),
      );
      expect(map.visualLineCount, 4);
      expect(map.lineAt(2).start, 15);
      map.update(map.text, chips: ChipMap(const [small]));
      expect(map.visualLineCount, 5);
      map.update(map.text, chips: ChipMap(const [small]));
      expect(map.visualLineCount, 5);
    });

    test('keeps a pill in a later paragraph as an edit shifts it', () {
      final map = DisplayMap(widthOf: width, width: 8)
        ..update(
          'a\n$text',
          chips: ChipMap(const [
            WidthOverride(span: Span(6, 12), label: ' 📄 f.txt ', width: 10),
          ]),
        );
      expect(map.lineAt(2).start, 6);
      final changes = ChangeSet.of(const [
        Change(from: 0, to: 0, insert: 'x'),
      ], map.text.length);
      map.update(
        changes.apply(map.text),
        changes: changes,
        chips: ChipMap(const [
          WidthOverride(span: Span(7, 13), label: ' 📄 f.txt ', width: 10),
        ]),
      );
      expect(map.lineAt(2).start, 7);
      expect(map.lineAt(2).end, 13);
      expect(map.unitsOf(map.lineAt(2)).single, isA<PillUnit>());
      expect(map.offsetToCell(12), const EditorCell(row: 2, column: 0));
    });
  });

  group('WrappedParagraph with chips', () {
    test('breaks on either side of a pill and keeps a wide pill whole', () {
      final chips = ChipMap(const [
        WidthOverride(span: Span(2, 4), label: ' wide pill ', width: 11),
      ]);
      final paragraph = WrappedParagraph.wrap('ab@cde', 6, width, chips: chips);
      expect(paragraph.lineStarts, [0, 2, 4]);
    });
  });
}
