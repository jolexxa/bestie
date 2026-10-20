import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:test/test.dart';

void main() {
  group('EditorDocument', () {
    test('starts with the cursor at the end of its text', () {
      final document = EditorDocument(text: 'hello');
      expect(document.selection, Selection.cursor(5));
      expect(document.length, 5);
      expect(EditorDocument.empty().text, '');
      expect(EditorDocument.empty().selection, Selection.cursor(0));
    });

    test('clamps a selection past its text', () {
      final document = EditorDocument(
        text: 'hi',
        selection: Selection.cursor(9),
      );
      expect(document.selection, Selection.cursor(2));
    });

    test('keeps the selection on grapheme boundaries', () {
      final document = EditorDocument(
        text: 'a😀b',
        selection: Selection.cursor(2),
      );
      expect(document.selection, Selection.cursor(3));
    });

    test('reports the selected text', () {
      final document = EditorDocument(
        text: 'hello',
        selection: Selection.single(const SelectionRange(anchor: 4, head: 1)),
      );
      expect(document.selectedText, 'ell');
      expect(document.withSelection(Selection.cursor(0)).selectedText, '');
    });

    test('applies a change set and follows the text with the selection', () {
      final document = EditorDocument(
        text: 'hello',
        selection: Selection.cursor(0),
      );
      final result = document.apply(
        ChangeSet.of(const [Change.insert(0, 'ab')], 5),
      );
      expect(result, isA<Applied>());
      final applied = (result as Applied).document;
      expect(applied.text, 'abhello');
      expect(applied.selection, Selection.cursor(2));
    });

    test('takes an explicit selection when applying', () {
      final document = EditorDocument(text: 'hello');
      final result = document.apply(
        ChangeSet.of(const [Change.insert(0, 'ab')], 5),
        selection: Selection.cursor(1),
      );
      expect((result as Applied).document.selection, Selection.cursor(1));
    });

    test('rejects a change set made against another length', () {
      final document = EditorDocument(text: 'hello');
      final result = document.apply(
        ChangeSet.of(const [Change.insert(0, 'ab')], 3),
      );
      expect(result, isA<ChangeRejected>());
      final rejected = result as ChangeRejected;
      expect(rejected.expectedLength, 3);
      expect(rejected.actual, 5);
    });

    test('compares by value', () {
      expect(EditorDocument(text: 'a'), EditorDocument(text: 'a'));
      expect(
        EditorDocument(text: 'a').hashCode,
        EditorDocument(text: 'a').hashCode,
      );
      expect(EditorDocument(text: 'a'), isNot(EditorDocument(text: 'b')));
      expect(
        EditorDocument(text: 'a').toString(),
        'EditorDocument(1 chars, Selection([SelectionRange(1 → 1)], main: 0))',
      );
    });
  });
}
