import 'package:meta/meta.dart';

/// A terminal cell inside the editor: [row] down from the first visible
/// row, [column] across from the left edge.
@immutable
final class EditorCell {
  /// The cell at [row] and [column].
  const EditorCell({required this.row, required this.column});

  /// The visual row, counting from zero.
  final int row;

  /// The visual column, counting from zero.
  final int column;

  @override
  bool operator ==(Object other) =>
      other is EditorCell && other.row == row && other.column == column;

  @override
  int get hashCode => Object.hash(row, column);

  @override
  String toString() => 'EditorCell($row, $column)';
}
