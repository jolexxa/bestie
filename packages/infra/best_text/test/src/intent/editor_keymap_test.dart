import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/indent.dart';
import 'package:best_text/src/intent/editor_intent.dart';
import 'package:best_text/src/intent/editor_keymap.dart';
import 'package:nocterm/nocterm.dart'
    show KeyboardEvent, LogicalKey, ModifierKeys;
import 'package:test/test.dart';

KeyboardEvent key(
  LogicalKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
  String? character,
}) => KeyboardEvent(
  logicalKey: key,
  character: character,
  modifiers: ModifierKeys(ctrl: ctrl, shift: shift, alt: alt, meta: meta),
);

void main() {
  const multiline = EditorKeymap(multiline: true, indent: IndentPolicy.off());
  const singleLine = EditorKeymap(multiline: false, indent: IndentPolicy.off());
  const indenting = EditorKeymap(
    multiline: true,
    indent: IndentPolicy(unit: '  '),
  );

  group('EditorKeymap', () {
    test('keeps modifier shortcuts and Tab out of inserted text', () {
      expect(
        singleLine.intentFor(key(LogicalKey.tab, character: '\t')),
        isNull,
      );
      expect(
        singleLine.intentFor(key(LogicalKey.keyP, meta: true, character: 'p')),
        isNull,
      );
      expect(
        singleLine.intentFor(key(LogicalKey.keyC, ctrl: true, character: 'c')),
        isNull,
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyN, ctrl: true, character: 'n')),
        isNull,
      );
      expect(
        multiline.intentFor(
          key(LogicalKey.keyQ, ctrl: true, alt: true, character: '@'),
        ),
        const InsertText('@'),
      );
    });

    test('leaves Ctrl+C and Tab to the host', () {
      expect(multiline.intentFor(key(LogicalKey.keyC, ctrl: true)), isNull);
      expect(multiline.intentFor(key(LogicalKey.tab)), isNull);
      expect(multiline.intentFor(key(LogicalKey.tab, shift: true)), isNull);
      const editing = EditorKeymap(
        multiline: true,
        indent: IndentPolicy.off(),
        tokenMode: TokenMode.draft,
      );
      expect(editing.intentFor(key(LogicalKey.tab)), const AcceptToken());
      expect(editing.intentFor(key(LogicalKey.tab, shift: true)), isNull);
      const popup = EditorKeymap(
        multiline: true,
        indent: IndentPolicy.off(),
        tokenMode: TokenMode.popup,
      );
      expect(
        popup.intentFor(key(LogicalKey.arrowUp)),
        const MoveSuggestion(Direction.backward),
      );
      expect(
        popup.intentFor(key(LogicalKey.arrowDown)),
        const MoveSuggestion(Direction.forward),
      );
      expect(popup.intentFor(key(LogicalKey.tab)), const AcceptSuggestion());
      expect(popup.intentFor(key(LogicalKey.enter)), const AcceptSuggestion());
      expect(
        popup.intentFor(key(LogicalKey.enter, shift: true)),
        const InsertNewline(),
      );
      expect(popup.intentFor(key(LogicalKey.escape)), const DismissPopup());
      expect(multiline.intentFor(key(LogicalKey.escape)), isNull);
    });

    test('indents with Tab when the policy is on', () {
      expect(indenting.intentFor(key(LogicalKey.tab)), const Indent());
      expect(
        indenting.intentFor(key(LogicalKey.tab, shift: true)),
        const Outdent(),
      );
    });

    test('maps Enter and its newline chords', () {
      expect(multiline.intentFor(key(LogicalKey.enter)), const Submit());
      expect(
        multiline.intentFor(key(LogicalKey.enter, shift: true)),
        const InsertNewline(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.enter, ctrl: true)),
        const InsertNewline(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.enter, alt: true)),
        const InsertNewline(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyJ, ctrl: true)),
        const InsertNewline(),
      );
    });

    test('maps deletion keys', () {
      expect(
        multiline.intentFor(key(LogicalKey.backspace)),
        const DeleteBackward(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.delete)),
        const DeleteForward(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.backspace, ctrl: true)),
        const DeleteWordBackward(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.backspace, alt: true)),
        const DeleteWordBackward(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.delete, alt: true)),
        const DeleteWordForward(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyD, alt: true)),
        const DeleteWordForward(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyD, alt: true, ctrl: true)),
        isNull,
      );
    });

    test('maps horizontal motion with word and selection modifiers', () {
      expect(
        multiline.intentFor(key(LogicalKey.arrowLeft)),
        const MoveByGrapheme(Direction.backward, extend: false),
      );
      expect(
        multiline.intentFor(key(LogicalKey.arrowRight, shift: true)),
        const MoveByGrapheme(Direction.forward, extend: true),
      );
      expect(
        multiline.intentFor(key(LogicalKey.arrowLeft, ctrl: true)),
        const MoveByWord(Direction.backward, extend: false),
      );
      expect(
        multiline.intentFor(key(LogicalKey.arrowRight, alt: true, shift: true)),
        const MoveByWord(Direction.forward, extend: true),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyB, alt: true)),
        const MoveByWord(Direction.backward, extend: false),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyF, alt: true)),
        const MoveByWord(Direction.forward, extend: false),
      );
    });

    test('maps vertical motion only in multi-line fields', () {
      expect(
        multiline.intentFor(key(LogicalKey.arrowUp)),
        const MoveByLine(Direction.backward, extend: false),
      );
      expect(
        multiline.intentFor(key(LogicalKey.arrowDown, shift: true)),
        const MoveByLine(Direction.forward, extend: true),
      );
      expect(
        multiline.intentFor(key(LogicalKey.pageUp)),
        const MoveByPage(Direction.backward, extend: false),
      );
      expect(
        multiline.intentFor(key(LogicalKey.pageDown, shift: true)),
        const MoveByPage(Direction.forward, extend: true),
      );
      expect(singleLine.intentFor(key(LogicalKey.arrowUp)), isNull);
      expect(singleLine.intentFor(key(LogicalKey.arrowDown)), isNull);
      expect(singleLine.intentFor(key(LogicalKey.pageUp)), isNull);
      expect(singleLine.intentFor(key(LogicalKey.pageDown)), isNull);
    });

    test('maps Home and End to line and document edges', () {
      expect(
        multiline.intentFor(key(LogicalKey.home)),
        const MoveToLineEdge(Direction.backward, extend: false),
      );
      expect(
        multiline.intentFor(key(LogicalKey.end, shift: true)),
        const MoveToLineEdge(Direction.forward, extend: true),
      );
      expect(
        multiline.intentFor(key(LogicalKey.home, ctrl: true)),
        const MoveToDocumentEdge(Direction.backward, extend: false),
      );
      expect(
        multiline.intentFor(key(LogicalKey.end, ctrl: true, shift: true)),
        const MoveToDocumentEdge(Direction.forward, extend: true),
      );
    });

    test('maps editing chords', () {
      expect(
        multiline.intentFor(key(LogicalKey.keyA, ctrl: true)),
        const SelectAll(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyX, ctrl: true)),
        const Cut(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyT, ctrl: true)),
        const Transpose(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyZ, ctrl: true)),
        const Undo(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyZ, meta: true)),
        const Undo(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyZ, ctrl: true, shift: true)),
        const Redo(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyZ, meta: true, shift: true)),
        const Redo(),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyY, ctrl: true)),
        const Redo(),
      );
    });

    test("inserts the event character, else the key's printable form", () {
      expect(
        multiline.intentFor(key(LogicalKey.keyA, character: 'a')),
        const InsertText('a'),
      );
      expect(
        multiline.intentFor(key(LogicalKey.keyA, character: 'é')),
        const InsertText('é'),
      );
      expect(multiline.intentFor(key(LogicalKey.space)), const InsertText(' '));
      expect(
        multiline.intentFor(key(LogicalKey.digit7)),
        const InsertText('7'),
      );
      expect(multiline.intentFor(key(LogicalKey.at)), const InsertText('@'));
      expect(multiline.intentFor(key(LogicalKey.f1)), isNull);
      expect(multiline.intentFor(key(LogicalKey.keyA)), isNull);
    });
  });

  test('intents compare by value', () {
    expect(const InsertText('a'), const InsertText('a'));
    expect(const InsertText('a').hashCode, const InsertText('a').hashCode);
    expect(const InsertText('a'), isNot(const InsertText('b')));
    expect(
      const MoveByWord(Direction.forward, extend: false),
      isNot(const MoveByGrapheme(Direction.forward, extend: false)),
    );
    expect(
      const MoveByWord(Direction.forward, extend: false).hashCode,
      isNot(const MoveByGrapheme(Direction.forward, extend: false).hashCode),
    );
  });
}
