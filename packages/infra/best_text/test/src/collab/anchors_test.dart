import 'package:best_text/src/collab/anchors.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:test/test.dart';

void main() {
  final insertAtFive = ChangeSet.of(const [Change.insert(5, 'abc')], 10);
  final deleteAround = ChangeSet.of(const [
    Change.delete(from: 3, to: 8),
  ], 10);

  group('Anchor', () {
    test('stays before text inserted at it unless it leans after', () {
      expect(const Anchor(5).map(insertAtFive), const Anchor(5));
      expect(
        const Anchor(5, bias: Bias.after).map(insertAtFive),
        const Anchor(8, bias: Bias.after),
      );
      expect(const Anchor(7).map(insertAtFive), const Anchor(10));
    });

    test('collapses to the start of a deleted span', () {
      expect(const Anchor(6).map(deleteAround), const Anchor(3));
      expect(const Anchor(9).map(deleteAround), const Anchor(4));
    });

    test('compares by value', () {
      expect(const Anchor(1), const Anchor(1));
      expect(const Anchor(1).hashCode, const Anchor(1).hashCode);
      expect(const Anchor(1), isNot(const Anchor(1, bias: Bias.after)));
      expect(const Anchor(1).toString(), 'Anchor(1, before)');
    });
  });

  group('AnchoredRange', () {
    test('maps both ends and reads back as a selection range', () {
      const range = AnchoredRange(anchor: Anchor(2), head: Anchor(7));
      expect(range.range, const SelectionRange(anchor: 2, head: 7));
      expect(
        range.map(insertAtFive).range,
        const SelectionRange(anchor: 2, head: 10),
      );
      expect(
        AnchoredRange.cursor(9).map(deleteAround).range,
        const SelectionRange.cursor(4),
      );
    });

    test('compares by value', () {
      expect(AnchoredRange.cursor(3), AnchoredRange.cursor(3));
      expect(
        AnchoredRange.cursor(3).hashCode,
        AnchoredRange.cursor(3).hashCode,
      );
      expect(AnchoredRange.cursor(3), isNot(AnchoredRange.cursor(4)));
      expect(
        AnchoredRange.cursor(3).toString(),
        'AnchoredRange(Anchor(3, before) → Anchor(3, before))',
      );
    });
  });
}
