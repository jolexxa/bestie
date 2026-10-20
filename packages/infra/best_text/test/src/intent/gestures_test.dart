import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/intent/editor_intent.dart';
import 'package:best_text/src/intent/gestures.dart';
import 'package:test/test.dart';

void main() {
  const interval = Duration(milliseconds: 400);
  const cell = EditorCell(row: 0, column: 3);
  const other = EditorCell(row: 1, column: 3);
  final start = DateTime(2026);

  ClickTransition feed(ClickState state, ClickEvent event) =>
      state.on(event, interval: interval);

  group('ClickState', () {
    test('a press places the cursor and starts a drag', () {
      final pressed = feed(ClickState.initial, Press(cell, at: start));
      expect(pressed.intent, const PlaceCursor(cell));
      expect(pressed.state, isA<Dragging>());
      final dragging = pressed.state as Dragging;
      expect(dragging.anchor, cell);
      expect(dragging.granularity, Granularity.grapheme);
      expect(dragging.count, 1);
    });

    test('dragging extends by the press granularity and release ends it', () {
      final pressed = feed(ClickState.initial, Press(cell, at: start));
      final dragged = feed(pressed.state, const Drag(other));
      expect(
        dragged.intent,
        const ExtendSelectionTo(other, Granularity.grapheme),
      );
      expect(dragged.state, same(pressed.state));
      final released = feed(dragged.state, const Release());
      expect(released.intent, const EndDrag());
      expect(released.state, isA<Clicked>());
      expect((released.state as Clicked).count, 1);
    });

    test(
      'a second press on the same cell within the interval selects a word',
      () {
        var state = feed(ClickState.initial, Press(cell, at: start)).state;
        state = feed(state, const Release()).state;
        final second = feed(
          state,
          Press(cell, at: start.add(const Duration(milliseconds: 200))),
        );
        expect(second.intent, const SelectAt(cell, Granularity.word));
        final dragged = feed(second.state, const Drag(other));
        expect(
          dragged.intent,
          const ExtendSelectionTo(other, Granularity.word),
        );
      },
    );

    test('a third press selects a paragraph and a fourth starts over', () {
      var state = ClickState.initial;
      var at = start;
      ClickTransition press() {
        at = at.add(const Duration(milliseconds: 100));
        final transition = feed(state, Press(cell, at: at));
        state = feed(transition.state, const Release()).state;
        return transition;
      }

      press();
      press();
      expect(press().intent, const SelectAt(cell, Granularity.paragraph));
      expect(press().intent, const PlaceCursor(cell));
    });

    test('the count resets after the interval or on another cell', () {
      var state = feed(ClickState.initial, Press(cell, at: start)).state;
      state = feed(state, const Release()).state;
      final late = feed(
        state,
        Press(cell, at: start.add(const Duration(milliseconds: 401))),
      );
      expect(late.intent, const PlaceCursor(cell));
      final elsewhere = feed(
        state,
        Press(other, at: start.add(const Duration(milliseconds: 100))),
      );
      expect(elsewhere.intent, const PlaceCursor(other));
    });

    test('shift-press moves the head to the cell and then drags', () {
      var state = feed(ClickState.initial, Press(cell, at: start)).state;
      state = feed(state, const Release()).state;
      final shifted = feed(state, Press(other, at: start, shift: true));
      expect(shifted.intent, const MoveHeadTo(other));
      expect(shifted.state, isA<Dragging>());
      final dragged = feed(shifted.state, const Drag(cell));
      expect(
        dragged.intent,
        const ExtendSelectionTo(cell, Granularity.grapheme),
      );
    });

    test('a press while dragging starts a fresh click', () {
      final pressed = feed(ClickState.initial, Press(cell, at: start)).state;
      final again = feed(pressed, Press(other, at: start));
      expect(again.intent, const PlaceCursor(other));
    });

    test('cancel forgets everything and idle ignores the rest', () {
      final pressed = feed(ClickState.initial, Press(cell, at: start)).state;
      expect(feed(pressed, const CancelGesture()).state, isA<Idle>());
      for (final event in const [Drag(cell), Release(), CancelGesture()]) {
        final transition = feed(ClickState.initial, event);
        expect(transition.state, isA<Idle>());
        expect(transition.intent, isNull);
      }
      final clicked = feed(pressed, const Release()).state;
      for (final event in const [Drag(cell), Release(), CancelGesture()]) {
        final transition = feed(clicked, event);
        expect(transition.state, same(clicked));
        expect(transition.intent, isNull);
      }
    });
  });
}
