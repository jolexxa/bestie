import 'package:nocterm/nocterm.dart' show BoxBorder, Color, EdgeInsets;

/// A frame around the editor: a border, a fill and padding inside them.
final class EditorDecoration {
  /// A frame of [border], swapped for [focusedBorder] while focused, filled
  /// with [fillColor], with [contentPadding] inside.
  const EditorDecoration({
    this.border,
    this.focusedBorder,
    this.fillColor,
    this.contentPadding,
  });

  /// The border while unfocused, and while focused without [focusedBorder].
  final BoxBorder? border;

  /// The border while focused.
  final BoxBorder? focusedBorder;

  /// The background inside the border.
  final Color? fillColor;

  /// Space between the border and the text; one cell each side by default.
  final EdgeInsets? contentPadding;

  /// True when the decoration draws anything.
  bool get isVisible => border != null || fillColor != null;
}

/// How the text cursor is drawn.
enum CursorShape {
  /// A filled block over the character.
  block,

  /// An underline beneath the character.
  underline,

  /// An outlined block; drawn as a filled block in a terminal.
  blockOutline,
}
