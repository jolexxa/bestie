import 'package:best_text/src/core/atomic_ranges.dart';
import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/span.dart';
import 'package:test/test.dart';

void main() {
  const atoms = AtomicRanges([Span(2, 6), Span(10, 14)]);

  group('AtomicRanges', () {
    test('finds the atom strictly around an offset', () {
      expect(atoms.enclosing(3), const Span(2, 6));
      expect(atoms.enclosing(2), isNull);
      expect(atoms.enclosing(6), isNull);
      expect(AtomicRanges.none.enclosing(3), isNull);
    });

    test('finds the atom ending at an offset in a direction', () {
      expect(atoms.endingAt(6, Direction.backward), const Span(2, 6));
      expect(atoms.endingAt(10, Direction.forward), const Span(10, 14));
      expect(atoms.endingAt(6, Direction.forward), isNull);
      expect(
        const AtomicRanges([Span(3, 3)]).endingAt(3, Direction.backward),
        isNull,
      );
    });

    test('snaps an inside offset out toward the direction', () {
      expect(atoms.snap(4, Direction.backward), 2);
      expect(atoms.snap(4, Direction.forward), 6);
      expect(atoms.snap(8, Direction.forward), 8);
    });

    test('snaps an inside offset to the nearer edge', () {
      expect(atoms.snapToNearest(3), 2);
      expect(atoms.snapToNearest(5), 6);
      expect(atoms.snapToNearest(4), 6);
      expect(atoms.snapToNearest(8), 8);
    });

    test('pushes selection edges outward around atoms', () {
      expect(
        atoms.snapOutward(const SelectionRange(anchor: 3, head: 12)),
        const SelectionRange(anchor: 2, head: 14),
      );
      expect(
        atoms.snapOutward(const SelectionRange(anchor: 12, head: 3)),
        const SelectionRange(anchor: 14, head: 2),
      );
      expect(
        atoms.snapOutward(const SelectionRange.cursor(3)),
        const SelectionRange.cursor(2),
      );
    });
  });
}
