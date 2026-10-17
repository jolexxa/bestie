import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

/// A screen with the shape of the chat page: a flexible timeline between
/// chrome that gives way in a declared order.
enum _Row { topBar, timeline, input, zone, statusBar }

const _order = DropOrder<_Row>(
  parts: [
    DropPart(_Row.topBar, ideal: 1),
    DropPart(_Row.timeline, ideal: 20, min: 9),
    DropPart(_Row.input, ideal: 6),
    DropPart(_Row.zone, ideal: 4),
    DropPart(_Row.statusBar, ideal: 1),
  ],
  steps: [
    DropStep.shrink(_Row.zone, to: 1),
    DropStep.shrink(_Row.input, to: 1),
    DropStep.remove(_Row.topBar),
    DropStep.remove(_Row.zone),
    DropStep.remove(_Row.statusBar),
  ],
);

void main() {
  group('DropOrder.fit', () {
    test('leaves the ideal alone when it fits', () {
      final layout = _order.fit(32);
      expect(layout.extentOf(_Row.timeline), 20);
      expect(layout.used, 32);
      expect(layout.stepsApplied, 0);
    });

    test('hands extra room to the flexible part', () {
      final layout = _order.fit(40);
      expect(layout.extentOf(_Row.timeline), 28);
      expect(layout.used, 40);
    });

    test('the flexible part gives way first, down to its minimum', () {
      final layout = _order.fit(25);
      expect(layout.extentOf(_Row.timeline), 13);
      expect(layout.extentOf(_Row.zone), 4);
      expect(layout.stepsApplied, 0);

      final floor = _order.fit(21);
      expect(floor.extentOf(_Row.timeline), 9);
      expect(floor.stepsApplied, 0);
    });

    test('applies steps in order and stops as soon as it fits', () {
      final layout = _order.fit(18);
      expect(layout.extentOf(_Row.zone), 1);
      expect(layout.extentOf(_Row.input), 6);
      expect(layout.stepsApplied, 1);
    });

    test('returns what a step freed to the flexible part', () {
      final layout = _order.fit(20);
      expect(layout.extentOf(_Row.zone), 1);
      expect(layout.extentOf(_Row.timeline), 11);
      expect(layout.used, 20);
    });

    test('removes a part', () {
      final layout = _order.fit(12);
      expect(layout.shows(_Row.topBar), isFalse);
      expect(layout.extentOf(_Row.topBar), isNull);
      expect(layout.extentOf(_Row.input), 1);
      expect(layout.stepsApplied, 3);
    });

    test('skips a step for a part already gone', () {
      const order = DropOrder<_Row>(
        parts: [
          DropPart(_Row.topBar, ideal: 1),
          DropPart(_Row.input, ideal: 3),
        ],
        steps: [
          DropStep.remove(_Row.topBar),
          DropStep.remove(_Row.topBar),
          DropStep.shrink(_Row.input, to: 1),
        ],
      );
      final layout = order.fit(1);
      expect(layout.shows(_Row.topBar), isFalse);
      expect(layout.extentOf(_Row.input), 1);
      expect(layout.stepsApplied, 3);
    });

    test('never grows a part through a shrink step', () {
      const order = DropOrder<_Row>(
        parts: [DropPart(_Row.input, ideal: 2), DropPart(_Row.zone, ideal: 2)],
        steps: [DropStep.shrink(_Row.input, to: 5), DropStep.remove(_Row.zone)],
      );
      final layout = order.fit(2);
      expect(layout.extentOf(_Row.input), 2);
      expect(layout.shows(_Row.zone), isFalse);
    });

    test('returns the stack as it stands when the steps run out', () {
      final layout = _order.fit(3);
      expect(layout.shows(_Row.timeline), isTrue);
      expect(layout.extentOf(_Row.timeline), 9);
      expect(layout.extentOf(_Row.input), 1);
      expect(layout.used, 10);
      expect(layout.stepsApplied, 5);
    });

    test('restores every flexible part before stretching the first', () {
      const order = DropOrder<_Row>(
        parts: [
          DropPart(_Row.topBar, ideal: 3, min: 1),
          DropPart(_Row.input, ideal: 10),
          DropPart(_Row.zone, ideal: 3, min: 1),
          DropPart(_Row.statusBar, ideal: 10),
        ],
        steps: [DropStep.remove(_Row.statusBar)],
      );

      final squeezed = order.fit(14);
      expect(squeezed.extentOf(_Row.topBar), 3);
      expect(squeezed.extentOf(_Row.zone), 1);
      expect(squeezed.used, 14);

      final freed = order.fit(15);
      expect(freed.extentOf(_Row.topBar), 3);
      expect(freed.extentOf(_Row.zone), 2);
      expect(freed.used, 15);

      final roomy = order.fit(20);
      expect(roomy.extentOf(_Row.topBar), 7);
      expect(roomy.extentOf(_Row.zone), 3);
    });

    test('a flexible part already at its minimum gives nothing', () {
      const order = DropOrder<_Row>(
        parts: [DropPart(_Row.timeline, ideal: 9, min: 9)],
        steps: [],
      );
      expect(order.fit(5).extentOf(_Row.timeline), 9);
    });
  });
}
