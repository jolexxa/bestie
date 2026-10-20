import 'package:best_text/src/core/editor_cell.dart';
import 'package:test/test.dart';

void main() {
  test('EditorCell compares by row and column', () {
    const cell = EditorCell(row: 1, column: 2);
    expect(cell, const EditorCell(row: 1, column: 2));
    expect(cell.hashCode, const EditorCell(row: 1, column: 2).hashCode);
    expect(cell, isNot(const EditorCell(row: 2, column: 1)));
    expect(cell.toString(), 'EditorCell(1, 2)');
  });
}
