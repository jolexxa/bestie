import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_cell.dart';
import 'package:meta/meta.dart';

/// What a key or mouse gesture asks the editor to do. Keys and the mouse
/// both end here, so the editor has one place that touches the document.
@immutable
sealed class EditorIntent {
  const EditorIntent();
}

/// Type [text] at the cursor, replacing the selection.
final class InsertText extends EditorIntent {
  /// Insert [text].
  const InsertText(this.text);

  /// What to insert.
  final String text;

  @override
  bool operator ==(Object other) => other is InsertText && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

/// Break the line at the cursor.
final class InsertNewline extends EditorIntent {
  /// Insert a newline.
  const InsertNewline();
}

/// Hand the text to the host.
final class Submit extends EditorIntent {
  /// Submit the text.
  const Submit();
}

/// Delete one grapheme before the cursor, or the selection.
final class DeleteBackward extends EditorIntent {
  /// Backspace.
  const DeleteBackward();
}

/// Delete one grapheme after the cursor, or the selection.
final class DeleteForward extends EditorIntent {
  /// Delete.
  const DeleteForward();
}

/// Delete back to the start of the word, or the selection.
final class DeleteWordBackward extends EditorIntent {
  /// Word backspace.
  const DeleteWordBackward();
}

/// Delete forward to the next word stop, or the selection.
final class DeleteWordForward extends EditorIntent {
  /// Word delete.
  const DeleteWordForward();
}

/// A motion with a direction that may extend the selection.
sealed class Motion extends EditorIntent {
  /// A motion in [direction], extending the selection when [extend].
  const Motion(this.direction, {required this.extend});

  /// Which way to move.
  final Direction direction;

  /// Whether the anchor stays where it is.
  final bool extend;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is Motion &&
      other.direction == direction &&
      other.extend == extend;

  @override
  int get hashCode => Object.hash(runtimeType, direction, extend);
}

/// Move one grapheme.
final class MoveByGrapheme extends Motion {
  /// Move one grapheme in [direction].
  const MoveByGrapheme(super.direction, {required super.extend});
}

/// Move one word.
final class MoveByWord extends Motion {
  /// Move one word in [direction].
  const MoveByWord(super.direction, {required super.extend});
}

/// Move one visual line up or down.
final class MoveByLine extends Motion {
  /// Move one line in [direction].
  const MoveByLine(super.direction, {required super.extend});
}

/// Move one page of visible rows.
final class MoveByPage extends Motion {
  /// Move one page in [direction].
  const MoveByPage(super.direction, {required super.extend});
}

/// Move to the start or end of the visual line.
final class MoveToLineEdge extends Motion {
  /// Move to the line's edge in [direction].
  const MoveToLineEdge(super.direction, {required super.extend});
}

/// Move to the start or end of the text.
final class MoveToDocumentEdge extends Motion {
  /// Move to the text's edge in [direction].
  const MoveToDocumentEdge(super.direction, {required super.extend});
}

/// Select everything.
final class SelectAll extends EditorIntent {
  /// Select all.
  const SelectAll();
}

/// Copy the selection out and delete it.
final class Cut extends EditorIntent {
  /// Cut.
  const Cut();
}

/// Swap the graphemes around the cursor.
final class Transpose extends EditorIntent {
  /// Transpose.
  const Transpose();
}

/// Undo the actor's latest group.
final class Undo extends EditorIntent {
  /// Undo.
  const Undo();
}

/// Redo the actor's latest undone group.
final class Redo extends EditorIntent {
  /// Redo.
  const Redo();
}

/// Indent the cursor or the selected lines by one unit.
final class Indent extends EditorIntent {
  /// Indent.
  const Indent();
}

/// Remove one unit of indentation from the selected lines.
final class Outdent extends EditorIntent {
  /// Outdent.
  const Outdent();
}

/// Stop editing the token under the cursor and let it resolve.
final class AcceptToken extends EditorIntent {
  /// Accept the token.
  const AcceptToken();
}

/// Move the popup's highlight one item in [direction].
final class MoveSuggestion extends EditorIntent {
  /// Move toward [direction]; backward is up.
  const MoveSuggestion(this.direction);

  /// Which way the highlight goes.
  final Direction direction;

  @override
  bool operator ==(Object other) =>
      other is MoveSuggestion && other.direction == direction;

  @override
  int get hashCode => direction.hashCode;
}

/// Replace the token under edit with the highlighted suggestion.
final class AcceptSuggestion extends EditorIntent {
  /// Accept the highlighted suggestion.
  const AcceptSuggestion();
}

/// Close the popup and keep typing.
final class DismissPopup extends EditorIntent {
  /// Close the popup.
  const DismissPopup();
}

/// What the keys around a token do: nothing special, accept a draft, or
/// drive the suggestion popup.
enum TokenMode {
  /// No token is under edit.
  none,

  /// A token is under edit and Tab accepts it.
  draft,

  /// The popup is open and the arrows, Tab, Enter and Escape drive it.
  popup,
}

/// How much a mouse selection takes at a time.
enum Granularity {
  /// One grapheme.
  grapheme,

  /// Whole words.
  word,

  /// Whole paragraphs.
  paragraph,
}

/// Put the cursor at [cell].
final class PlaceCursor extends EditorIntent {
  /// Place the cursor at [cell].
  const PlaceCursor(this.cell);

  /// Where the click landed.
  final EditorCell cell;

  @override
  bool operator ==(Object other) => other is PlaceCursor && other.cell == cell;

  @override
  int get hashCode => cell.hashCode;
}

/// Move the head to [cell] and leave the anchor where it is.
final class MoveHeadTo extends EditorIntent {
  /// Extend the selection to [cell].
  const MoveHeadTo(this.cell);

  /// Where the click landed.
  final EditorCell cell;

  @override
  bool operator ==(Object other) => other is MoveHeadTo && other.cell == cell;

  @override
  int get hashCode => cell.hashCode;
}

/// Select the word or paragraph at [cell].
final class SelectAt extends EditorIntent {
  /// Select a [granularity]-sized unit at [cell].
  const SelectAt(this.cell, this.granularity);

  /// Where the click landed.
  final EditorCell cell;

  /// What to select.
  final Granularity granularity;

  @override
  bool operator ==(Object other) =>
      other is SelectAt &&
      other.cell == cell &&
      other.granularity == granularity;

  @override
  int get hashCode => Object.hash(cell, granularity);
}

/// Extend the selection from its anchor to [cell], in whole units of
/// [granularity].
final class ExtendSelectionTo extends EditorIntent {
  /// Extend to [cell] by [granularity].
  const ExtendSelectionTo(this.cell, this.granularity);

  /// Where the pointer is.
  final EditorCell cell;

  /// What the drag takes at a time.
  final Granularity granularity;

  @override
  bool operator ==(Object other) =>
      other is ExtendSelectionTo &&
      other.cell == cell &&
      other.granularity == granularity;

  @override
  int get hashCode => Object.hash(cell, granularity);
}

/// The mouse button came up after a drag.
final class EndDrag extends EditorIntent {
  /// End the drag.
  const EndDrag();
}
