import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:test/test.dart';

void main() {
  group('SelectionRange', () {
    test('orders its ends', () {
      const range = SelectionRange(anchor: 5, head: 2);
      expect(range.start, 2);
      expect(range.end, 5);
      expect(range.isCollapsed, isFalse);
      expect(const SelectionRange.cursor(3).isCollapsed, isTrue);
    });

    test('moves its head and clamps', () {
      const range = SelectionRange(anchor: 1, head: 4);
      expect(range.withHead(9), const SelectionRange(anchor: 1, head: 9));
      expect(
        const SelectionRange(anchor: -1, head: 9).clampTo(4),
        const SelectionRange(anchor: 0, head: 4),
      );
    });

    test('a cursor follows an insertion at its position', () {
      final changes = ChangeSet.of(const [Change.insert(2, 'ab')], 4);
      expect(
        const SelectionRange.cursor(2).map(changes),
        const SelectionRange.cursor(4),
      );
    });

    test(
      'an expanded range keeps its text when text is inserted at its edges',
      () {
        final changes = ChangeSet.of(const [
          Change.insert(1, 'x'),
          Change.insert(3, 'y'),
        ], 4);
        expect(
          const SelectionRange(anchor: 1, head: 3).map(changes),
          const SelectionRange(anchor: 2, head: 4),
        );
        expect(
          const SelectionRange(anchor: 3, head: 1).map(changes),
          const SelectionRange(anchor: 4, head: 2),
        );
      },
    );

    test('compares by value', () {
      expect(
        const SelectionRange(anchor: 1, head: 2),
        const SelectionRange(anchor: 1, head: 2),
      );
      expect(
        const SelectionRange(anchor: 1, head: 2).hashCode,
        const SelectionRange(anchor: 1, head: 2).hashCode,
      );
      expect(
        const SelectionRange(anchor: 1, head: 2),
        isNot(const SelectionRange(anchor: 2, head: 1)),
      );
      expect(
        const SelectionRange(anchor: 1, head: 2).toString(),
        'SelectionRange(1 → 2)',
      );
    });
  });

  group('Selection', () {
    test('needs at least one range addressed by mainIndex', () {
      expect(() => Selection(ranges: const []), throwsA(isA<AssertionError>()));
      expect(
        () => Selection(ranges: const [SelectionRange.cursor(0)], mainIndex: 1),
        throwsA(isA<AssertionError>()),
      );
    });

    test('exposes the main range', () {
      final selection = Selection(
        ranges: const [
          SelectionRange.cursor(0),
          SelectionRange(anchor: 2, head: 5),
        ],
        mainIndex: 1,
      );
      expect(selection.main, const SelectionRange(anchor: 2, head: 5));
      expect(selection.isCollapsed, isFalse);
      expect(Selection.cursor(3).isCollapsed, isTrue);
      expect(Selection.cursor(3).main, const SelectionRange.cursor(3));
    });

    test('replaces the main range only', () {
      final selection = Selection(
        ranges: const [SelectionRange.cursor(0), SelectionRange.cursor(4)],
        mainIndex: 1,
      );
      final updated = selection.withMain(const SelectionRange.cursor(7));
      expect(updated.ranges, const [
        SelectionRange.cursor(0),
        SelectionRange.cursor(7),
      ]);
      expect(updated.mainIndex, 1);
    });

    test('maps and clamps every range', () {
      final selection = Selection(
        ranges: const [SelectionRange.cursor(0), SelectionRange.cursor(4)],
        mainIndex: 1,
      );
      final changes = ChangeSet.of(const [Change.insert(0, 'ab')], 4);
      expect(selection.map(changes).ranges, const [
        SelectionRange.cursor(2),
        SelectionRange.cursor(6),
      ]);
      expect(selection.clampTo(2).ranges, const [
        SelectionRange.cursor(0),
        SelectionRange.cursor(2),
      ]);
    });

    test('compares by value', () {
      expect(Selection.cursor(1), Selection.cursor(1));
      expect(Selection.cursor(1).hashCode, Selection.cursor(1).hashCode);
      expect(Selection.cursor(1), isNot(Selection.cursor(2)));
      expect(
        Selection.cursor(1),
        isNot(
          Selection(
            ranges: const [SelectionRange.cursor(1), SelectionRange.cursor(1)],
          ),
        ),
      );
      expect(
        Selection(
          ranges: const [SelectionRange.cursor(1), SelectionRange.cursor(1)],
        ),
        isNot(
          Selection(
            ranges: const [SelectionRange.cursor(1), SelectionRange.cursor(1)],
            mainIndex: 1,
          ),
        ),
      );
      expect(
        Selection.cursor(1).toString(),
        'Selection([SelectionRange(1 → 1)], main: 0)',
      );
    });
  });
}
