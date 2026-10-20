import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/indent.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:best_text/src/core/word_rules.dart';
import 'package:characters/characters.dart';
import 'package:test/test.dart';

import '../../support/random_edits.dart';

const ops = EditingOps(words: WordRules(WordJump.endOfWord));
const indented = EditingOps(
  words: WordRules(WordJump.endOfWord),
  indent: IndentPolicy(unit: '  '),
);

EditorDocument doc(String text, [int? cursor]) => EditorDocument(
  text: text,
  selection: Selection.cursor(cursor ?? text.length),
);

EditorDocument selected(String text, int anchor, int head) => EditorDocument(
  text: text,
  selection: Selection.single(SelectionRange(anchor: anchor, head: head)),
);

/// The document after [result], or the input when nothing changed.
EditorDocument after(EditorDocument document, OpResult result) =>
    switch (result) {
      Edited(:final changes, :final selection) =>
        (document.apply(changes, selection: selection) as Applied).document,
      Moved(:final selection) => document.withSelection(selection),
      Unchanged() => document,
    };

void main() {
  group('insert', () {
    test('inserts at the cursor and moves past the text', () {
      final result = after(doc('ab', 1), ops.insert(doc('ab', 1), 'XY'));
      expect(result.text, 'aXYb');
      expect(result.selection, Selection.cursor(3));
    });

    test('replaces the selection', () {
      final result = after(
        selected('hello', 4, 1),
        ops.insert(selected('hello', 4, 1), '-'),
      );
      expect(result.text, 'h-o');
      expect(result.selection, Selection.cursor(2));
    });

    test('keeps the other ranges in step', () {
      final document = EditorDocument(
        text: 'abc',
        selection: Selection(
          ranges: const [SelectionRange.cursor(0), SelectionRange.cursor(3)],
        ),
      );
      final result = after(document, ops.insert(document, 'ZZ'));
      expect(result.selection.ranges, const [
        SelectionRange.cursor(2),
        SelectionRange.cursor(5),
      ]);
    });

    test('does nothing for empty text at a cursor', () {
      expect(ops.insert(doc('ab'), ''), isA<Unchanged>());
    });

    test('respects a grapheme limit', () {
      const limited = EditingOps(
        words: WordRules(WordJump.endOfWord),
        maxLength: 3,
      );
      expect(limited.insert(doc('ab'), '😀'), isA<Edited>());
      expect(limited.insert(doc('ab😀'), 'c'), isA<Unchanged>());
      expect(limited.insert(selected('ab😀', 0, 3), 'c'), isA<Edited>());
    });
  });

  group('insertNewline', () {
    test('inserts a bare newline without auto-indent', () {
      expect(after(doc('  a'), ops.insertNewline(doc('  a'))).text, '  a\n');
    });

    test('copies the line indentation with auto-indent', () {
      final result = after(
        doc('  a\n\tb', 3),
        indented.insertNewline(doc('  a\n\tb', 3)),
      );
      expect(result.text, '  a\n  \n\tb');
      expect(result.selection, Selection.cursor(6));
    });

    test('keeps a whitespace-only line', () {
      expect(
        after(doc('   '), indented.insertNewline(doc('   '))).text,
        '   \n   ',
      );
    });
  });

  group('replaceText and paste', () {
    test('replaces everything with the cursor at the end', () {
      final result = after(
        doc('old', 1),
        ops.replaceText(doc('old', 1), 'new text'),
      );
      expect(result.text, 'new text');
      expect(result.selection, Selection.cursor(8));
      expect(ops.replaceText(doc('same'), 'same'), isA<Unchanged>());
    });

    test('pastes cleaned text', () {
      final result = after(
        doc('a'),
        ops.paste(doc('a'), 'x\r\ny', singleLine: false),
      );
      expect(result.text, 'ax\ny');
      final single = after(
        doc('a'),
        ops.paste(doc('a'), 'x\r\ny', singleLine: true),
      );
      expect(single.text, 'ax y');
      expect(
        ops.paste(doc('a'), '\u001b[0m', singleLine: true),
        isA<Unchanged>(),
      );
    });
  });

  group('deletion', () {
    test('backspace removes one grapheme', () {
      final result = after(doc('a😀'), ops.deleteBackward(doc('a😀')));
      expect(result.text, 'a');
      expect(result.selection, Selection.cursor(1));
      expect(ops.deleteBackward(doc('a', 0)), isA<Unchanged>());
    });

    test('backspace removes the selection first', () {
      expect(
        after(
          selected('abcd', 3, 1),
          ops.deleteBackward(selected('abcd', 3, 1)),
        ).text,
        'ad',
      );
    });

    test('backspace removes an indent unit on a unit boundary', () {
      expect(
        after(doc('    x', 4), indented.deleteBackward(doc('    x', 4))).text,
        '  x',
      );
      expect(
        after(doc('    x', 2), indented.deleteBackward(doc('    x', 2))).text,
        '  x',
      );
      expect(
        after(doc('   x', 3), indented.deleteBackward(doc('   x', 3))).text,
        '  x',
      );
      expect(
        after(doc('  x', 3), indented.deleteBackward(doc('  x', 3))).text,
        '  ',
      );
      expect(
        after(doc('a\n  x', 4), indented.deleteBackward(doc('a\n  x', 4))).text,
        'a\nx',
      );
      expect(
        after(doc('\t\tx', 2), indented.deleteBackward(doc('\t\tx', 2))).text,
        '\tx',
      );
    });

    test('delete removes the grapheme after the cursor', () {
      final result = after(doc('😀a', 0), ops.deleteForward(doc('😀a', 0)));
      expect(result.text, 'a');
      expect(result.selection, Selection.cursor(0));
      expect(ops.deleteForward(doc('a')), isA<Unchanged>());
      expect(
        after(
          selected('abcd', 1, 3),
          ops.deleteForward(selected('abcd', 1, 3)),
        ).text,
        'ad',
      );
    });

    test('word deletion goes to word boundaries', () {
      expect(
        after(doc('one two'), ops.deleteWordBackward(doc('one two'))).text,
        'one ',
      );
      expect(
        after(doc('one two', 0), ops.deleteWordForward(doc('one two', 0))).text,
        ' two',
      );
      expect(ops.deleteWordBackward(doc('x', 0)), isA<Unchanged>());
      expect(ops.deleteWordForward(doc('x')), isA<Unchanged>());
      expect(
        after(
          selected('abcd', 1, 3),
          ops.deleteWordBackward(selected('abcd', 1, 3)),
        ).text,
        'ad',
      );
      expect(
        after(
          selected('abcd', 1, 3),
          ops.deleteWordForward(selected('abcd', 1, 3)),
        ).text,
        'ad',
      );
    });

    test('deleteSelection needs a selection', () {
      expect(ops.deleteSelection(doc('ab')), isA<Unchanged>());
    });
  });

  group('transpose', () {
    test('swaps around the cursor and moves past the pair', () {
      final result = after(doc('abc', 1), ops.transpose(doc('abc', 1)));
      expect(result.text, 'bac');
      expect(result.selection, Selection.cursor(2));
    });

    test('swaps the last two at the end', () {
      final result = after(doc('a😀'), ops.transpose(doc('a😀')));
      expect(result.text, '😀a');
      expect(result.selection, Selection.cursor(3));
    });

    test('needs two graphemes and a cursor past the start', () {
      expect(ops.transpose(doc('abc', 0)), isA<Unchanged>());
      expect(ops.transpose(doc('a')), isA<Unchanged>());
    });
  });

  group('motion', () {
    test('moves by grapheme', () {
      expect(
        after(
          doc('a😀b', 1),
          ops.moveByGrapheme(doc('a😀b', 1), Direction.forward, extend: false),
        ).selection,
        Selection.cursor(3),
      );
      expect(
        after(
          doc('a😀b', 3),
          ops.moveByGrapheme(doc('a😀b', 3), Direction.backward, extend: false),
        ).selection,
        Selection.cursor(1),
      );
      expect(
        ops.moveByGrapheme(doc('a', 0), Direction.backward, extend: false),
        isA<Unchanged>(),
      );
    });

    test('collapses a selection to its edge', () {
      expect(
        after(
          selected('abcd', 1, 3),
          ops.moveByGrapheme(
            selected('abcd', 1, 3),
            Direction.backward,
            extend: false,
          ),
        ).selection,
        Selection.cursor(1),
      );
      expect(
        after(
          selected('abcd', 3, 1),
          ops.moveByGrapheme(
            selected('abcd', 3, 1),
            Direction.forward,
            extend: false,
          ),
        ).selection,
        Selection.cursor(3),
      );
    });

    test('extends from the anchor', () {
      final result = after(
        doc('abcd', 1),
        ops.moveByGrapheme(doc('abcd', 1), Direction.forward, extend: true),
      );
      expect(result.selection.main, const SelectionRange(anchor: 1, head: 2));
    });

    test('moves by word, document edges and explicit offsets', () {
      expect(
        after(
          doc('one two', 0),
          ops.moveByWord(doc('one two', 0), Direction.forward, extend: false),
        ).selection,
        Selection.cursor(3),
      );
      expect(
        after(
          doc('one two'),
          ops.moveByWord(doc('one two'), Direction.backward, extend: true),
        ).selection.main,
        const SelectionRange(anchor: 7, head: 4),
      );
      expect(
        after(
          doc('abc'),
          ops.moveToDocumentStart(doc('abc'), extend: false),
        ).selection,
        Selection.cursor(0),
      );
      expect(
        after(
          doc('abc', 0),
          ops.moveToDocumentEnd(doc('abc', 0), extend: true),
        ).selection.main,
        const SelectionRange(anchor: 0, head: 3),
      );
      expect(
        after(
          doc('a😀b', 0),
          ops.moveTo(doc('a😀b', 0), 2, extend: false),
        ).selection,
        Selection.cursor(1),
      );
      expect(ops.moveTo(doc('abc', 1), 1, extend: false), isA<Unchanged>());
    });
  });

  group('selection', () {
    test('selects all, a word and a paragraph', () {
      expect(
        after(doc('ab'), ops.selectAll(doc('ab'))).selection.main,
        const SelectionRange(anchor: 0, head: 2),
      );
      expect(
        after(
          doc('one two', 5),
          ops.selectWordAt(doc('one two', 5), 5),
        ).selection.main,
        const SelectionRange(anchor: 4, head: 7),
      );
      expect(
        after(
          doc('a\nbc\nd', 0),
          ops.selectParagraphAt(doc('a\nbc\nd', 0), 3),
        ).selection.main,
        const SelectionRange(anchor: 2, head: 4),
      );
    });
  });

  group('indentation', () {
    test('is ignored when the policy is off', () {
      expect(ops.indentSelection(doc('a')), isA<Unchanged>());
      expect(ops.outdentSelection(doc('  a')), isA<Unchanged>());
    });

    test('inserts a unit at a cursor', () {
      final result = after(
        doc('ab', 1),
        indented.indentSelection(doc('ab', 1)),
      );
      expect(result.text, 'a  b');
      expect(result.selection, Selection.cursor(3));
    });

    test('indents every line the selection touches and grows around them', () {
      final document = selected('one\ntwo\nthree\n', 1, 9);
      final result = after(document, indented.indentSelection(document));
      expect(result.text, '  one\n  two\n  three\n');
      expect(result.selection.main, const SelectionRange(anchor: 3, head: 15));
    });

    test('leaves out a line the selection only ends at the start of', () {
      final document = selected('one\ntwo\n', 0, 4);
      final result = after(document, indented.indentSelection(document));
      expect(result.text, '  one\ntwo\n');
      expect(result.selection.main, const SelectionRange(anchor: 0, head: 6));
    });

    test('outdents every line by up to one unit', () {
      final document = selected('  one\n two\nthree', 2, 12);
      final result = after(document, indented.outdentSelection(document));
      expect(result.text, 'one\ntwo\nthree');
      expect(result.selection.main, const SelectionRange(anchor: 0, head: 9));
      expect(indented.outdentSelection(doc('x', 0)), isA<Unchanged>());
    });
  });

  group('properties', () {
    final edits = RandomEdits(11);

    test('every result leaves the selection on grapheme boundaries', () {
      for (var round = 0; round < 300; round++) {
        var document = doc(edits.text(maxLength: 16), 0);
        document = document.withSelection(
          Selection.cursor(
            document.text.snapToGrapheme(
              edits.offset(document.length),
              Bias.before,
            ),
          ),
        );
        final steps = <OpResult Function(EditorDocument)>[
          (d) => ops.insert(d, edits.text(maxLength: 3)),
          ops.deleteBackward,
          ops.deleteForward,
          ops.transpose,
          (d) => ops.moveByGrapheme(d, Direction.forward, extend: edits.coin()),
          (d) =>
              ops.moveByGrapheme(d, Direction.backward, extend: edits.coin()),
          (d) => ops.moveByWord(d, Direction.forward, extend: edits.coin()),
          ops.deleteWordBackward,
          (d) => ops.selectWordAt(d, edits.offset(d.length)),
        ];
        for (var step = 0; step < 12; step++) {
          final op = steps[edits.offset(steps.length - 1)];
          document = after(document, op(document));
          for (final range in document.selection.ranges) {
            expect(
              document.text.isGraphemeBoundary(range.anchor),
              isTrue,
              reason: '${document.text.codeUnits} ${document.selection}',
            );
            expect(
              document.text.isGraphemeBoundary(range.head),
              isTrue,
              reason: '${document.text.codeUnits} ${document.selection}',
            );
          }
          expect(document.text.characters.string, document.text);
        }
      }
    });
  });
}
