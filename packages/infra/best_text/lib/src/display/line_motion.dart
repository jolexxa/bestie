import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/display/display_map.dart';

/// Motions that need the wrapped layout: up, down, page and line edges.
final class LineMotion {
  /// Motions over [map].
  const LineMotion(this.map);

  /// The layout the motions read.
  final DisplayMap map;

  /// Moves the cursor [rows] visual rows (negative is up), landing as
  /// close to [targetColumn] as the row allows.
  OpResult moveByRows(
    EditorDocument document,
    int rows, {
    required int targetColumn,
    required bool extend,
  }) {
    final head = document.selection.main.head;
    final row = map.lineOf(head).row;
    final targetRow = (row + rows).clamp(0, map.visualLineCount - 1);
    if (targetRow == row) return const Unchanged();
    return _moveHead(
      document,
      map.offsetAtColumn(targetRow, targetColumn),
      extend: extend,
    );
  }

  /// Moves the cursor to the start or end of its visual row.
  OpResult moveToLineEdge(
    EditorDocument document,
    Direction direction, {
    required bool extend,
  }) {
    final line = map.lineOf(document.selection.main.head);
    final target = direction == Direction.backward ? line.start : line.end;
    return _moveHead(document, target, extend: extend);
  }

  OpResult _moveHead(
    EditorDocument document,
    int target, {
    required bool extend,
  }) {
    final range = document.selection.main;
    final moved = extend
        ? range.withHead(target)
        : SelectionRange.cursor(target);
    if (moved == range) return const Unchanged();
    return Moved(document.selection.withMain(moved));
  }
}
