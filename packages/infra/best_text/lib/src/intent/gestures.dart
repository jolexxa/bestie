import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/intent/editor_intent.dart';
import 'package:meta/meta.dart';

/// Something the mouse did inside the editor.
@immutable
sealed class ClickEvent {
  const ClickEvent();
}

/// The primary button went down at [cell] at time [at].
final class Press extends ClickEvent {
  /// A press at [cell], with [shift] held or not.
  const Press(this.cell, {required this.at, this.shift = false});

  /// Where the press landed.
  final EditorCell cell;

  /// When it landed.
  final DateTime at;

  /// Whether Shift was held, which extends the selection instead.
  final bool shift;
}

/// The pointer moved to [cell] with the button still down.
final class Drag extends ClickEvent {
  /// A drag to [cell].
  const Drag(this.cell);

  /// Where the pointer is now.
  final EditorCell cell;
}

/// The button came up.
final class Release extends ClickEvent {
  /// A release.
  const Release();
}

/// The gesture was taken away before the button came up.
final class CancelGesture extends ClickEvent {
  /// A cancellation.
  const CancelGesture();
}

/// The result of feeding a [ClickEvent] to a [ClickState]: the next state
/// and the intent the event produced, if any.
@immutable
final class ClickTransition {
  /// Move to [state], emitting [intent] when there is one.
  const ClickTransition(this.state, [this.intent]);

  /// The state after the event.
  final ClickState state;

  /// What the event asks the editor to do.
  final EditorIntent? intent;
}

/// The click counter and drag tracker, as one state machine.
///
/// Presses on the same cell within the click interval count up: one places the
/// cursor, two select a word, three a paragraph, and the count wraps. A
/// drag after a press extends the selection in that press's unit.
@immutable
sealed class ClickState {
  const ClickState();

  /// The state before any press.
  static const ClickState initial = Idle();

  /// The state and intent after [event], counting clicks within [interval].
  ClickTransition on(ClickEvent event, {required Duration interval});

  /// The transition every state shares for a press: count it and select
  /// accordingly, or extend to it when Shift is held.
  ClickTransition _press(Press press, int count) {
    if (press.shift) {
      return ClickTransition(
        Dragging(
          anchor: press.cell,
          granularity: Granularity.grapheme,
          count: 1,
          at: press.at,
        ),
        ExtendSelectionTo(press.cell, Granularity.grapheme),
      );
    }
    final granularity = switch (count) {
      1 => Granularity.grapheme,
      2 => Granularity.word,
      _ => Granularity.paragraph,
    };
    final intent = count == 1
        ? PlaceCursor(press.cell)
        : SelectAt(press.cell, granularity);
    return ClickTransition(
      Dragging(
        anchor: press.cell,
        granularity: granularity,
        count: count,
        at: press.at,
      ),
      intent,
    );
  }
}

/// Nothing is pressed and no click is recent.
final class Idle extends ClickState {
  /// Nothing happening.
  const Idle();

  @override
  ClickTransition on(ClickEvent event, {required Duration interval}) =>
      switch (event) {
        Press() => _press(event, 1),
        Drag() || Release() || CancelGesture() => const ClickTransition(Idle()),
      };
}

/// The button is up after [count] presses on [cell], the last at [at].
final class Clicked extends ClickState {
  /// [count] presses on [cell], the latest at [at].
  const Clicked({required this.count, required this.cell, required this.at});

  /// How many presses so far.
  final int count;

  /// Where they landed.
  final EditorCell cell;

  /// When the latest landed.
  final DateTime at;

  @override
  ClickTransition on(ClickEvent event, {required Duration interval}) {
    switch (event) {
      case Press():
        final continues =
            event.cell == cell && event.at.difference(at) <= interval;
        final next = continues ? (count % 3) + 1 : 1;
        return _press(event, next);
      case Drag() || Release() || CancelGesture():
        return ClickTransition(this);
    }
  }
}

/// The button is down since a press at [anchor], after [count] presses.
final class Dragging extends ClickState {
  /// A press at [anchor] held down, selecting by [granularity].
  const Dragging({
    required this.anchor,
    required this.granularity,
    required this.count,
    required this.at,
  });

  /// Where the press landed.
  final EditorCell anchor;

  /// What a drag takes at a time.
  final Granularity granularity;

  /// How many presses led here.
  final int count;

  /// When the press landed.
  final DateTime at;

  @override
  ClickTransition on(ClickEvent event, {required Duration interval}) =>
      switch (event) {
        Press() => _press(event, 1),
        Drag(:final cell) => ClickTransition(
          this,
          ExtendSelectionTo(cell, granularity),
        ),
        Release() => ClickTransition(
          Clicked(count: count, cell: anchor, at: at),
          const EndDrag(),
        ),
        CancelGesture() => const ClickTransition(Idle()),
      };
}
