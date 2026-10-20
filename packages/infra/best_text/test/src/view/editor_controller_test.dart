import 'package:best_text/best_text.dart';
import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/word_rules.dart';
import 'package:test/test.dart';

void main() {
  group('EditorController', () {
    test('starts with the given text and the cursor at its end', () {
      final controller = EditorController(text: 'abc');
      expect(controller.text, 'abc');
      expect(controller.selection, Selection.cursor(3));
      expect(controller.version, 0);
      expect(controller.history.canUndo(Actor.user), isFalse);
    });

    test('loading text forgets the history and the recent changes', () {
      var notified = 0;
      final controller = EditorController(text: 'abc')
        ..addListener(() => notified++)
        ..apply(
          ChangeSet.of(const [Change.insert(3, 'd')], 3),
          actor: Actor.user,
          kind: EditKind.typing,
        );
      expect(controller.changesSince(0), isNotNull);
      controller.text = 'new';
      expect(controller.history.canUndo(Actor.user), isFalse);
      expect(controller.changesSince(1), isNull);
      expect(controller.version, 2);
      controller.text = 'new';
      expect(controller.version, 2);
      expect(notified, 2);
    });

    test('setting the selection closes the undo group without a change', () {
      var notified = 0;
      final controller = EditorController(text: 'abc')
        ..addListener(() => notified++)
        ..selection = Selection.cursor(1);
      expect(controller.selection, Selection.cursor(1));
      expect(controller.version, 0);
      controller.selection = Selection.cursor(1);
      expect(notified, 1);
    });

    test('composes the changes since a version it remembers', () {
      final controller = EditorController(text: 'ab')
        ..apply(
          ChangeSet.of(const [Change.insert(2, 'c')], 2),
          actor: Actor.user,
          kind: EditKind.typing,
        )
        ..apply(
          ChangeSet.of(const [Change.insert(0, 'z')], 3),
          actor: Actor.user,
          kind: EditKind.typing,
        );
      expect(controller.changesSince(0)!.apply('ab'), 'zabc');
      expect(controller.changesSince(1)!.apply('abc'), 'zabc');
      expect(controller.changesSince(2)!.isEmpty, isTrue);
      for (var round = 0; round < 10; round++) {
        controller.apply(
          ChangeSet.of([Change.insert(0, '$round')], controller.text.length),
          actor: Actor.user,
          kind: EditKind.typing,
        );
      }
      expect(controller.changesSince(1), isNull);
    });

    test('rejects a change set of the wrong length', () {
      final controller = EditorController(text: 'ab');
      final result = controller.apply(
        ChangeSet.of(const [Change.insert(0, 'x')], 5),
        actor: Actor.user,
        kind: EditKind.typing,
      );
      expect(result, isA<ChangeRejected>());
      expect(controller.text, 'ab');
    });

    test('performs edits, moves and nothing', () {
      const ops = EditingOps(words: WordRules(WordJump.endOfWord));
      final controller = EditorController(text: 'ab');
      final document = controller.document;
      controller.perform(
        ops.insert(document, 'c'),
        actor: Actor.user,
        kind: EditKind.typing,
      );
      expect(controller.text, 'abc');
      controller.perform(
        ops.moveByGrapheme(
          controller.document,
          Direction.backward,
          extend: false,
        ),
        actor: Actor.user,
        kind: EditKind.other,
      );
      expect(controller.selection, Selection.cursor(2));
      controller.perform(
        const Unchanged(),
        actor: Actor.user,
        kind: EditKind.other,
      );
      expect(controller.version, 1);
    });

    test('undoes and redoes through the history', () {
      final controller = EditorController(text: 'ab')
        ..apply(
          ChangeSet.of(const [Change.insert(2, 'c')], 2),
          actor: Actor.user,
          kind: EditKind.typing,
          selection: Selection.cursor(3),
        );
      expect(controller.undo(Actor.user), isA<Undone>());
      expect(controller.text, 'ab');
      expect(controller.redo(Actor.user), isA<Undone>());
      expect(controller.text, 'abc');
      expect(controller.selection, Selection.cursor(3));
      expect(controller.redo(Actor.user), isA<NothingToUndo>());
      expect(controller.version, 3);
    });

    test('clears and stops notifying after dispose', () {
      var notified = 0;
      final controller = EditorController(text: 'ab')
        ..addListener(() => notified++)
        ..clear();
      expect(controller.text, '');
      controller
        ..dispose()
        ..text = 'again';
      expect(notified, 1);
    });

    test('drops a removed listener', () {
      var notified = 0;
      void listener() => notified++;
      EditorController(text: 'ab')
        ..addListener(listener)
        ..removeListener(listener)
        ..text = 'c';
      expect(notified, 0);
    });
  });
}
