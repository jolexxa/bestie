import 'package:best_text/src/collab/anchors.dart';
import 'package:best_text/src/collab/remote_cursor.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:test/test.dart';

const ai = Actor('ai');
const other = Actor('other');

void main() {
  group('RemoteCursors', () {
    late RemoteCursors cursors;
    late int notified;

    setUp(() {
      notified = 0;
      cursors = RemoteCursors()..addListener(() => notified++);
    });

    test('places, lists, removes and clears cursors, telling listeners', () {
      cursors.place(ai, AnchoredRange.cursor(3));
      expect(cursors.of(ai), AnchoredRange.cursor(3));
      expect(cursors.all, [
        RemoteCursor(actor: ai, range: AnchoredRange.cursor(3)),
      ]);
      expect(cursors.all.single.head, 3);
      expect(notified, 1);
      cursors.place(ai, AnchoredRange.cursor(3));
      expect(notified, 1);
      cursors.remove(other);
      expect(notified, 1);
      cursors.remove(ai);
      expect(cursors.of(ai), isNull);
      expect(notified, 2);
      cursors.clear();
      expect(notified, 2);
      cursors
        ..place(other, AnchoredRange.cursor(0))
        ..clear();
      expect(cursors.all, isEmpty);
      expect(notified, 4);
    });

    test('follows the text through changes', () {
      cursors
        ..place(ai, AnchoredRange.cursor(6))
        ..mapThrough(ChangeSet.empty(10));
      expect(notified, 1);
      cursors.mapThrough(ChangeSet.of(const [Change.insert(0, 'xx')], 10));
      expect(cursors.of(ai), AnchoredRange.cursor(8));
      expect(notified, 2);
    });

    test('decorates selections but not bare cursors', () {
      cursors
        ..place(ai, AnchoredRange.cursor(2))
        ..place(
          other,
          const AnchoredRange(anchor: Anchor(8), head: Anchor(4)),
        );
      expect(cursors.decorationsIn(const Span(0, 10)), [
        const Decoration(Span(4, 8), RemoteMark(other)),
      ]);
      expect(cursors.decorationsIn(const Span(0, 3)), isEmpty);
    });

    test('a removed listener is no longer told', () {
      void listener() => notified += 10;
      cursors
        ..addListener(listener)
        ..removeListener(listener)
        ..place(ai, AnchoredRange.cursor(0));
      expect(notified, 1);
    });

    test('a cursor compares by value', () {
      final cursor = RemoteCursor(actor: ai, range: AnchoredRange.cursor(1));
      expect(cursor, RemoteCursor(actor: ai, range: AnchoredRange.cursor(1)));
      expect(
        cursor.hashCode,
        RemoteCursor(actor: ai, range: AnchoredRange.cursor(1)).hashCode,
      );
      expect(
        cursor,
        isNot(RemoteCursor(actor: other, range: AnchoredRange.cursor(1))),
      );
      expect(cursor.toString(), startsWith('RemoteCursor(Actor(ai)'));
    });
  });
}
