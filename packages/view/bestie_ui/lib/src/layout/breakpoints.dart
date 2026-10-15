/// The terminal's width class, which decides the app's structure.
enum WidthClass {
  /// Phones, tmux and editor splits: one view and the `‹ view ›` switcher.
  xs,

  /// The classic terminal: one view and view chips.
  s,

  /// Wide enough for the split: chat beside the workspace.
  m;

  /// Narrowest terminal that counts as this class.
  int get minColumns => switch (this) {
    WidthClass.xs => 0,
    WidthClass.s => 80,
    WidthClass.m => 120,
  };

  /// The class of a terminal [columns] wide.
  static WidthClass at(int columns) =>
      values.lastWhere((width) => columns >= width.minColumns);

  bool atLeast(WidthClass other) => index >= other.index;
}

/// The terminal's height class, which decides how much vertical room the
/// chrome takes.
enum HeightClass {
  /// The classic 24 rows: one-row cards, no mascot, a shorter input.
  short,

  /// Windows Terminal's 30 rows and up: everything.
  regular;

  /// Fewest rows that count as this class.
  int get minRows => switch (this) {
    HeightClass.short => 0,
    HeightClass.regular => 30,
  };

  /// The class of a terminal [rows] tall.
  static HeightClass at(int rows) =>
      values.lastWhere((height) => rows >= height.minRows);
}
