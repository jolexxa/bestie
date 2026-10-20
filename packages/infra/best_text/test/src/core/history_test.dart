import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

const ai = Actor('ai');

/// Drives a document and a history together the way the editor does.
final class Session {
  Session(this.history, String text)
    : document = EditorDocument(text: text, selection: Selection.cursor(0));

  final History history;
  EditorDocument document;

  void insert(
    int offset,
    String text, {
    Actor actor = Actor.user,
    EditKind kind = EditKind.typing,
  }) {
    apply(
      ChangeSet.of([Change.insert(offset, text)], document.length),
      actor: actor,
      kind: kind,
      cursor: offset + text.length,
    );
  }

  void delete(
    int from,
    int to, {
    Actor actor = Actor.user,
    EditKind kind = EditKind.deleting,
  }) {
    apply(
      ChangeSet.of([Change.delete(from: from, to: to)], document.length),
      actor: actor,
      kind: kind,
      cursor: from,
    );
  }

  void apply(
    ChangeSet changes, {
    required Actor actor,
    required EditKind kind,
    required int cursor,
  }) {
    history.record(
      changes: changes,
      before: document,
      actor: actor,
      kind: kind,
    );
    document =
        (document.apply(changes, selection: Selection.cursor(cursor))
                as Applied)
            .document;
  }

  void moveCursor(int offset) {
    history.cursorMoved();
    document = document.withSelection(Selection.cursor(offset));
  }

  UndoResult undo([Actor actor = Actor.user]) =>
      _take(history.undo(actor, document));

  UndoResult redo([Actor actor = Actor.user]) =>
      _take(history.redo(actor, document));

  UndoResult _take(UndoResult result) {
    if (result is Undone) {
      document =
          (document.apply(result.changes, selection: result.selection)
                  as Applied)
              .document;
    }
    return result;
  }
}

void main() {
  test('Actor compares by id', () {
    expect(const Actor('a'), const Actor('a'));
    expect(const Actor('a').hashCode, const Actor('a').hashCode);
    expect(const Actor('a'), isNot(ai));
    expect(ai.toString(), 'Actor(ai)');
  });

  group('History', () {
    test('has nothing to undo or redo at first', () {
      final history = History();
      final document = EditorDocument.empty();
      expect(history.canUndo(Actor.user), isFalse);
      expect(history.canRedo(Actor.user), isFalse);
      expect(history.undo(Actor.user, document), isA<NothingToUndo>());
      expect(history.redo(Actor.user, document), isA<NothingToUndo>());
      expect(history.grouping, isA<Closed>());
    });

    test('ignores an empty change set', () {
      final history = History()
        ..record(
          changes: ChangeSet.empty(3),
          before: EditorDocument(text: 'abc'),
          actor: Actor.user,
          kind: EditKind.typing,
        );
      expect(history.canUndo(Actor.user), isFalse);
    });

    test('undo restores the text and the selection before the group', () {
      final session = Session(History(), 'abc')
        ..moveCursor(1)
        ..insert(1, 'X');
      expect(session.document.text, 'aXbc');
      final result = session.undo();
      expect(result, isA<Undone>());
      expect(session.document.text, 'abc');
      expect(session.document.selection, Selection.cursor(1));
      expect(session.history.canRedo(Actor.user), isTrue);
    });

    test('redo reapplies the group and is cleared by a new edit', () {
      final session = Session(History(), 'abc')
        ..insert(3, 'X')
        ..undo()
        ..redo();
      expect(session.document.text, 'abcX');
      expect(session.document.selection, Selection.cursor(4));
      session
        ..undo()
        ..insert(0, 'Y');
      expect(session.history.canRedo(Actor.user), isFalse);
      expect(session.redo(), isA<NothingToUndo>());
    });

    test('consecutive typing joins one group', () {
      fakeAsync((async) {
        final session = Session(History(), '')..insert(0, 'h');
        async.elapse(const Duration(milliseconds: 100));
        session.insert(1, 'i');
        async.elapse(const Duration(milliseconds: 100));
        session.insert(2, '!');
        expect(session.history.grouping, isA<Open>());
        session.undo();
        expect(session.document.text, '');
        expect(session.document.selection, Selection.cursor(0));
      });
    });

    test('consecutive backspaces join one group', () {
      final session = Session(History(), 'abcd')
        ..moveCursor(4)
        ..delete(3, 4)
        ..delete(2, 3)
        ..undo();
      expect(session.document.text, 'abcd');
      expect(session.document.selection, Selection.cursor(4));
    });

    test('consecutive forward deletes join one group', () {
      final session = Session(History(), 'abcd')
        ..delete(1, 2)
        ..delete(1, 2);
      expect(session.document.text, 'ad');
      session.undo();
      expect(session.document.text, 'abcd');
    });

    test('a pause longer than the interval closes the group', () {
      fakeAsync((async) {
        final session = Session(History(clock: clock), '')..insert(0, 'a');
        async.elapse(const Duration(milliseconds: 600));
        session
          ..insert(1, 'b')
          ..undo();
        expect(session.document.text, 'a');
      });
    });

    test(
      'a cursor move, a newline, a paste and a kind switch close the group',
      () {
        final session = Session(History(), '')
          ..insert(0, 'a')
          ..moveCursor(1)
          ..insert(1, 'b')
          ..undo();
        expect(session.document.text, 'a');

        session
          ..insert(1, 'b')
          ..insert(2, '\n', kind: EditKind.other)
          ..insert(3, 'c')
          ..undo();
        expect(session.document.text, 'ab\n');
        session.undo();
        expect(session.document.text, 'ab');
        session.undo();
        expect(session.document.text, 'a');

        session
          ..insert(1, 'x')
          ..delete(1, 2)
          ..undo();
        expect(session.document.text, 'ax');
      },
    );

    test('typing away from the group edge starts a new group', () {
      final session = Session(History(), 'ab')
        ..insert(2, 'c')
        ..insert(0, 'z')
        ..undo();
      expect(session.document.text, 'abc');
    });

    test('a multi-change set never joins', () {
      final session = Session(History(), 'ab')
        ..insert(2, 'c')
        ..apply(
          ChangeSet.of(const [Change.insert(0, '['), Change.insert(3, ']')], 3),
          actor: Actor.user,
          kind: EditKind.typing,
          cursor: 5,
        );
      expect(session.document.text, '[abc]');
      session.undo();
      expect(session.document.text, 'abc');
      expect(session.history.grouping, isA<Closed>());
    });

    test('each actor undoes only its own groups', () {
      final session = Session(History(), 'hello')
        ..insert(5, ' world', kind: EditKind.other)
        ..insert(0, 'AI: ', actor: ai, kind: EditKind.other);
      expect(session.document.text, 'AI: hello world');
      expect(session.history.canUndo(ai), isTrue);
      session.undo();
      expect(session.document.text, 'AI: hello');
      session.undo(ai);
      expect(session.document.text, 'hello');
      session.redo();
      expect(session.document.text, 'hello world');
      session.redo(ai);
      expect(session.document.text, 'AI: hello world');
    });

    test('another actor closes the open group without clearing redo', () {
      final session = Session(History(), '')
        ..insert(0, 'a')
        ..undo()
        ..insert(0, 'B', actor: ai);
      expect(session.history.canRedo(Actor.user), isTrue);
      session.redo();
      expect(session.document.text, 'Ba');
    });

    test('a group survives another actor editing inside it', () {
      final session = Session(History(), 'start end')
        ..insert(5, ' middle', kind: EditKind.other)
        ..insert(8, 'XX', actor: ai, kind: EditKind.other);
      expect(session.document.text, 'start miXXddle end');
      session.undo();
      expect(session.document.text, 'startXX end');
      expect(session.document.selection, Selection.cursor(0));
      session.redo();
      expect(session.document.text, 'start miXXddle end');
    });

    test('an open group never accepts a free-form edit', () {
      final open = Open(
        actor: Actor.user,
        kind: EditKind.other,
        edge: 1,
        lastEditAt: DateTime(2026),
      );
      expect(
        open.accepts(
          Actor.user,
          EditKind.other,
          const Change.insert(1, 'a'),
          DateTime(2026),
          const Duration(seconds: 1),
        ),
        isFalse,
      );
    });

    test('undoing twice walks back two groups', () {
      final session = Session(History(), '')
        ..insert(0, 'one', kind: EditKind.other)
        ..insert(3, ' two', kind: EditKind.other)
        ..undo()
        ..undo();
      expect(session.document.text, '');
      expect(session.undo(), isA<NothingToUndo>());
      session
        ..redo()
        ..redo();
      expect(session.document.text, 'one two');
    });
  });
}
