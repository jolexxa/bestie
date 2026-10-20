import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/span.dart';
import 'package:test/test.dart';

void main() {
  group('Span', () {
    test('measures and tests offsets', () {
      const span = Span(2, 5);
      expect(span.length, 3);
      expect(span.isEmpty, isFalse);
      expect(const Span.empty(4).isEmpty, isTrue);
      expect(span.contains(2), isTrue);
      expect(span.contains(5), isFalse);
      expect(span.encloses(2), isFalse);
      expect(span.encloses(3), isTrue);
      expect(span.touches(5), isTrue);
      expect(span.touches(6), isFalse);
    });

    test('overlaps and intersects', () {
      const span = Span(2, 5);
      expect(span.overlaps(const Span(4, 8)), isTrue);
      expect(span.overlaps(const Span(5, 8)), isFalse);
      expect(span.intersect(const Span(4, 8)), const Span(4, 5));
      expect(span.intersect(const Span(5, 8)), const Span(5, 5));
      expect(span.intersect(const Span(6, 8)), isNull);
    });

    test('keeps inserted text at its edges outside', () {
      const span = Span(2, 5);
      final atStart = ChangeSet.of(const [Change.insert(2, 'xx')], 10);
      expect(span.map(atStart), const Span(4, 7));
      final atEnd = ChangeSet.of(const [Change.insert(5, 'xx')], 10);
      expect(span.map(atEnd), const Span(2, 5));
      final inside = ChangeSet.of(const [Change.insert(3, 'xx')], 10);
      expect(span.map(inside), const Span(2, 7));
    });

    test('collapses when deleted whole', () {
      const span = Span(2, 5);
      final deleted = ChangeSet.of(const [Change.delete(from: 1, to: 6)], 10);
      expect(span.map(deleted), const Span(1, 1));
    });

    test('compares by value', () {
      expect(const Span(1, 2), const Span(1, 2));
      expect(const Span(1, 2).hashCode, const Span(1, 2).hashCode);
      expect(const Span(1, 2), isNot(const Span(1, 3)));
      expect(const Span(1, 2).toString(), 'Span(1, 2)');
    });
  });
}
