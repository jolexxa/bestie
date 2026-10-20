import 'package:best_text/src/core/atomic_ranges.dart';
import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_document.dart';
import 'package:best_text/src/core/indent.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:best_text/src/core/word_rules.dart';
import 'package:characters/characters.dart';

/// What an editing operation asks the editor to do.
sealed class OpResult {
  const OpResult();
}

/// Apply [changes] and then select [selection].
final class Edited extends OpResult {
  /// The text changes and the selection to show after them.
  const Edited({required this.changes, required this.selection});

  /// The changes against the document the operation ran on.
  final ChangeSet changes;

  /// The selection after [changes].
  final Selection selection;
}

/// Select [selection]; the text is untouched.
final class Moved extends OpResult {
  /// The selection to show.
  const Moved(this.selection);

  /// The new selection.
  final Selection selection;
}

/// The operation had nothing to do.
final class Unchanged extends OpResult {
  /// Nothing happens.
  const Unchanged();
}

/// Which way a motion or deletion goes.
enum Direction {
  /// Toward the start of the text.
  backward,

  /// Toward the end of the text.
  forward,
}

/// Pure editing operations over a document.
///
/// Every operation returns an [OpResult]; none mutates anything. Motions
/// act on the selection's main range and leave the others in place, and
/// never land inside one of [atoms].
final class EditingOps {
  /// Operations under [words] and [indent], refusing to grow the text past
  /// [maxLength] graphemes when set.
  const EditingOps({
    required this.words,
    this.indent = const IndentPolicy.off(),
    this.atoms = AtomicRanges.none,
    this.maxLength,
  });

  /// Word boundaries for word motion and deletion.
  final WordRules words;

  /// Spans the cursor steps over as one unit.
  final AtomicRanges atoms;

  /// How Tab, Shift+Tab, Enter and Backspace treat indentation.
  final IndentPolicy indent;

  /// The most graphemes the text may hold, or null for no limit.
  final int? maxLength;

  /// Replaces the main range with [text] and puts the cursor after it.
  OpResult insert(EditorDocument document, String text) {
    final range = document.selection.main;
    if (text.isEmpty && range.isCollapsed) return const Unchanged();
    if (_exceedsMaxLength(document, range, text)) return const Unchanged();
    return _replace(document, range.start, range.end, text);
  }

  /// Inserts a newline, carrying the line's indentation forward when the
  /// policy asks for it.
  OpResult insertNewline(EditorDocument document) {
    if (!indent.autoIndent) return insert(document, '\n');
    final line = WordRules.paragraphAt(
      document.text,
      document.selection.main.start,
    );
    final lineText = document.text.substring(line.start, line.end);
    return insert(document, '\n${IndentPolicy.leadingWhitespace(lineText)}');
  }

  /// Replaces the whole text and puts the cursor at its end.
  OpResult replaceText(EditorDocument document, String text) {
    if (document.text == text) return const Unchanged();
    return _replace(document, 0, document.length, text);
  }

  /// Inserts pasted [text] after cleaning it.
  OpResult paste(
    EditorDocument document,
    String text, {
    required bool singleLine,
  }) => switch (cleanPaste(text, singleLine: singleLine)) {
    Pasted(:final text) => insert(document, text),
    NothingToPaste() => const Unchanged(),
  };

  /// Deletes the selection, else the grapheme before the cursor, else one
  /// indent unit when the cursor sits on a unit boundary in leading
  /// whitespace.
  OpResult deleteBackward(EditorDocument document) {
    final range = document.selection.main;
    if (!range.isCollapsed) return deleteSelection(document);
    if (range.head == 0) return const Unchanged();
    final atom = atoms.endingAt(range.head, Direction.backward);
    if (atom != null) return _replace(document, atom.start, range.head, '');
    final unitStart = _indentUnitBefore(document.text, range.head);
    final start =
        unitStart ?? document.text.previousGraphemeBoundary(range.head);
    return _replace(document, start, range.head, '');
  }

  /// Deletes the selection, else the grapheme after the cursor.
  OpResult deleteForward(EditorDocument document) {
    final range = document.selection.main;
    if (!range.isCollapsed) return deleteSelection(document);
    if (range.head >= document.length) return const Unchanged();
    final atom = atoms.endingAt(range.head, Direction.forward);
    final end = atom?.end ?? document.text.nextGraphemeBoundary(range.head);
    return _replace(document, range.head, end, '');
  }

  /// Deletes the selection, else back to the start of the word.
  OpResult deleteWordBackward(EditorDocument document) {
    final range = document.selection.main;
    if (!range.isCollapsed) return deleteSelection(document);
    final start = words.previousStart(document.text, range.head);
    if (start == range.head) return const Unchanged();
    return _replace(document, start, range.head, '');
  }

  /// Deletes the selection, else forward to the next word stop.
  OpResult deleteWordForward(EditorDocument document) {
    final range = document.selection.main;
    if (!range.isCollapsed) return deleteSelection(document);
    final end = words.nextStop(document.text, range.head);
    if (end == range.head) return const Unchanged();
    return _replace(document, range.head, end, '');
  }

  /// Deletes the main range's text.
  OpResult deleteSelection(EditorDocument document) {
    final range = document.selection.main;
    if (range.isCollapsed) return const Unchanged();
    return _replace(document, range.start, range.end, '');
  }

  /// Swaps the graphemes on either side of the cursor and moves past them;
  /// at the end of the text, swaps the last two.
  OpResult transpose(EditorDocument document) {
    final text = document.text;
    final head = document.selection.main.head;
    if (head == 0 || text.characters.length < 2) return const Unchanged();
    final atEnd = head >= text.length;
    final second = atEnd ? text.previousGraphemeBoundary(head) : head;
    final first = text.previousGraphemeBoundary(second);
    final secondEnd = text.nextGraphemeBoundary(second);
    final swapped =
        text.substring(second, secondEnd) + text.substring(first, second);
    return _replace(document, first, secondEnd, swapped);
  }

  /// Moves the cursor one grapheme, extending the selection when asked.
  OpResult moveByGrapheme(
    EditorDocument document,
    Direction direction, {
    required bool extend,
  }) {
    final range = document.selection.main;
    final text = document.text;
    final int target;
    if (!extend && !range.isCollapsed) {
      target = direction == Direction.backward ? range.start : range.end;
    } else {
      target = direction == Direction.backward
          ? text.previousGraphemeBoundary(range.head)
          : text.nextGraphemeBoundary(range.head);
    }
    return _moveHead(document, atoms.snap(target, direction), extend: extend);
  }

  /// Moves the cursor by one word, extending the selection when asked.
  OpResult moveByWord(
    EditorDocument document,
    Direction direction, {
    required bool extend,
  }) {
    final head = document.selection.main.head;
    final target = direction == Direction.backward
        ? words.previousStart(document.text, head)
        : words.nextStop(document.text, head);
    return _moveHead(document, atoms.snap(target, direction), extend: extend);
  }

  /// Moves the cursor to the start of the text.
  OpResult moveToDocumentStart(
    EditorDocument document, {
    required bool extend,
  }) => _moveHead(document, 0, extend: extend);

  /// Moves the cursor to the end of the text.
  OpResult moveToDocumentEnd(EditorDocument document, {required bool extend}) =>
      _moveHead(document, document.length, extend: extend);

  /// Puts the cursor at [offset], snapped to a grapheme boundary and out
  /// of any atom: to its nearer edge, or past it when extending across it.
  OpResult moveTo(
    EditorDocument document,
    int offset, {
    required bool extend,
  }) {
    final target = document.text.snapToGrapheme(offset, Bias.before);
    final anchor = document.selection.main.anchor;
    final snapped = extend
        ? atoms.snap(
            target,
            target >= anchor ? Direction.forward : Direction.backward,
          )
        : atoms.snapToNearest(target);
    return _moveHead(document, snapped, extend: extend);
  }

  /// Selects everything.
  OpResult selectAll(EditorDocument document) => _select(
    document,
    SelectionRange(anchor: 0, head: document.length),
  );

  /// Selects the word, whitespace run or punctuation run at [offset].
  OpResult selectWordAt(EditorDocument document, int offset) =>
      _select(document, WordRules.rangeAt(document.text, offset));

  /// Selects the paragraph at [offset].
  OpResult selectParagraphAt(EditorDocument document, int offset) =>
      _select(document, WordRules.paragraphAt(document.text, offset));

  /// Inserts one indent unit at a collapsed cursor, or indents every line
  /// the selection touches.
  OpResult indentSelection(EditorDocument document) {
    if (!indent.isOn) return const Unchanged();
    final range = document.selection.main;
    if (range.isCollapsed) return insert(document, indent.unit);
    final changes = ChangeSet.of(
      [
        for (final lineStart in _lineStartsIn(document.text, range))
          Change.insert(lineStart, indent.unit),
      ],
      document.length,
    );
    return Edited(
      changes: changes,
      selection: _mapKeepingEdges(document.selection, changes),
    );
  }

  /// Removes up to one indent unit from every line the selection touches.
  OpResult outdentSelection(EditorDocument document) {
    if (!indent.isOn) return const Unchanged();
    final text = document.text;
    final deletions = <Change>[];
    for (final lineStart in _lineStartsIn(text, document.selection.main)) {
      final line = WordRules.paragraphAt(text, lineStart);
      final length = indent.outdentLength(text.substring(line.start, line.end));
      if (length > 0) {
        deletions.add(Change.delete(from: lineStart, to: lineStart + length));
      }
    }
    if (deletions.isEmpty) return const Unchanged();
    final changes = ChangeSet.of(deletions, text.length);
    return Edited(changes: changes, selection: document.selection.map(changes));
  }

  OpResult _replace(EditorDocument document, int start, int end, String text) {
    final changes = ChangeSet.of(
      [Change(from: start, to: end, insert: text)],
      document.length,
    );
    final cursor = SelectionRange.cursor(start + text.length);
    return Edited(
      changes: changes,
      selection: document.selection.map(changes).withMain(cursor),
    );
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
    return _select(document, moved);
  }

  OpResult _select(EditorDocument document, SelectionRange range) {
    final snapped = atoms.snapOutward(range);
    if (snapped == document.selection.main) return const Unchanged();
    return Moved(document.selection.withMain(snapped));
  }

  bool _exceedsMaxLength(
    EditorDocument document,
    SelectionRange range,
    String text,
  ) {
    final limit = maxLength;
    if (limit == null) return false;
    final replaced = document.text.replaceRange(range.start, range.end, text);
    return replaced.characters.length > limit;
  }

  /// Where an indent unit ends at [offset] inside leading whitespace, the
  /// unit's start; otherwise null.
  int? _indentUnitBefore(String text, int offset) {
    if (!indent.isOn) return null;
    final line = WordRules.paragraphAt(text, offset);
    final column = offset - line.start;
    final leading = IndentPolicy.leadingWhitespace(
      text.substring(line.start, line.end),
    );
    final unitLength = indent.unit.length;
    final onUnitBoundary = column > 0 && column % unitLength == 0;
    if (column > leading.length || !onUnitBoundary) return null;
    final start = offset - unitLength;
    return text.substring(start, offset) == indent.unit ? start : null;
  }

  /// The start offset of every line that [range] touches; a range ending
  /// exactly at a line start leaves that line out.
  List<int> _lineStartsIn(String text, SelectionRange range) {
    final starts = <int>[WordRules.paragraphAt(text, range.start).start];
    var newline = text.indexOf('\n', starts.first);
    while (newline >= 0 && newline + 1 < range.end) {
      starts.add(newline + 1);
      newline = text.indexOf('\n', newline + 1);
    }
    return starts;
  }

  /// Maps [selection] so inserted text at a range's edge is covered by it.
  Selection _mapKeepingEdges(Selection selection, ChangeSet changes) =>
      Selection(
        ranges: [
          for (final range in selection.ranges)
            SelectionRange(
              anchor: changes.mapPos(range.anchor),
              head: changes.mapPos(range.head),
            ),
        ],
        mainIndex: selection.mainIndex,
      );
}
