import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/intent/editor_intent.dart';
import 'package:test/test.dart';

void main() {
  const cell = EditorCell(row: 0, column: 3);

  test('suggestion motion compares by direction', () {
    expect(
      MoveSuggestion(Direction.values.first),
      const MoveSuggestion(Direction.backward),
    );
    expect(
      MoveSuggestion(Direction.values.first).hashCode,
      const MoveSuggestion(Direction.backward).hashCode,
    );
    expect(
      const MoveSuggestion(Direction.backward),
      isNot(const MoveSuggestion(Direction.forward)),
    );
  });

  test('mouse intents compare by cell and granularity', () {
    expect(const PlaceCursor(cell), const PlaceCursor(cell));
    expect(const PlaceCursor(cell).hashCode, const PlaceCursor(cell).hashCode);
    expect(const MoveHeadTo(cell), const MoveHeadTo(cell));
    expect(const MoveHeadTo(cell).hashCode, const MoveHeadTo(cell).hashCode);
    expect(
      const MoveHeadTo(cell),
      isNot(const MoveHeadTo(EditorCell(row: 1, column: 3))),
    );
    expect(
      const SelectAt(cell, Granularity.word),
      const SelectAt(cell, Granularity.word),
    );
    expect(
      const SelectAt(cell, Granularity.word).hashCode,
      const SelectAt(cell, Granularity.word).hashCode,
    );
    expect(
      const SelectAt(cell, Granularity.word),
      isNot(const SelectAt(cell, Granularity.paragraph)),
    );
    expect(
      const ExtendSelectionTo(cell, Granularity.word),
      const ExtendSelectionTo(cell, Granularity.word),
    );
    expect(
      const ExtendSelectionTo(cell, Granularity.word).hashCode,
      const ExtendSelectionTo(cell, Granularity.word).hashCode,
    );
    expect(
      const ExtendSelectionTo(cell, Granularity.word),
      isNot(const ExtendSelectionTo(cell, Granularity.grapheme)),
    );
  });
}
