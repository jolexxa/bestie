import 'package:best_text/src/collab/remote_cursor.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/display/chip_map.dart';
import 'package:best_text/src/view/editor_decoration.dart';
import 'package:best_text/src/view/editor_theme.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart' show Color, TextStyle;

/// Everything the render object needs to draw one frame of the editor.
@immutable
final class EditorSnapshot {
  /// A frame showing [text] with [selection].
  const EditorSnapshot({
    required this.text,
    required this.selection,
    required this.multiline,
    required this.focused,
    required this.cursorVisible,
    required this.cursorShape,
    required this.selectionColor,
    required this.onSelectionColor,
    this.decorations = noDecorations,
    this.theme = EditorTheme.plain,
    this.chips = ChipMap.none,
    this.remoteCursors = const [],
    this.maxLines,
    this.placeholder,
    this.style,
    this.placeholderStyle,
    this.cursorColor,
    this.obscuringCharacter,
  });

  /// The text to lay out.
  final String text;

  /// The cursor and selected spans within [text].
  final Selection selection;

  /// Whether the text wraps and scrolls by row instead of by column.
  final bool multiline;

  /// The most rows shown at once, or null to show them all.
  final int? maxLines;

  /// Whether the editor has keyboard focus.
  final bool focused;

  /// Whether the cursor is in its visible blink phase.
  final bool cursorVisible;

  /// How the cursor is drawn.
  final CursorShape cursorShape;

  /// Text shown in place of empty [text].
  final String? placeholder;

  /// The style of [text].
  final TextStyle? style;

  /// The style of [placeholder].
  final TextStyle? placeholderStyle;

  /// The cursor's color, or null to invert the cell under it.
  final Color? cursorColor;

  /// The fill behind selected text.
  final Color selectionColor;

  /// The ink of selected text.
  final Color onSelectionColor;

  /// Where the styling of the text comes from.
  final DecorationSource decorations;

  /// What each decoration is painted with.
  final EditorTheme theme;

  /// The spans drawn as pills of their own width.
  final ChipMap chips;

  /// Other actors' cursors, painted at their heads.
  final List<RemoteCursor> remoteCursors;

  /// The character drawn in place of each code unit, or null to show the
  /// text itself.
  final String? obscuringCharacter;

  /// The text as it appears: [text], or one [obscuringCharacter] per code
  /// unit of it.
  String get displayText => switch (obscuringCharacter) {
    null => text,
    final character => character * text.length,
  };

  /// Whether a change from [other] to this needs a new layout rather than
  /// just a repaint.
  bool needsLayoutAfter(EditorSnapshot other) =>
      displayText != other.displayText ||
      chips != other.chips ||
      multiline != other.multiline ||
      maxLines != other.maxLines ||
      placeholder != other.placeholder;
}
