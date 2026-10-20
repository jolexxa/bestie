import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/editor_cell.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:best_text/src/display/paragraph_cache.dart';
import 'package:characters/characters.dart';

/// One visual row of the wrapped text.
final class VisualLine {
  /// The row showing `[start, end)` of the text.
  const VisualLine({required this.row, required this.start, required this.end});

  /// Which row, from the top of the whole text.
  final int row;

  /// Where the row's text starts.
  final int start;

  /// Where the row's text ends, exclusive, before any newline.
  final int end;
}

/// Maps text offsets to cells and back through a paragraph wrap cache.
///
/// A change rewraps only the paragraphs it touches; a width change
/// rewraps everything once. Rows map to paragraphs by prefix sums.
final class DisplayMap {
  /// A map wrapping at [width] cells under [widthOf], or never wrapping
  /// when [width] is null.
  DisplayMap({required GraphemeWidth widthOf, int? width})
    : _widthOf = widthOf,
      _width = width;

  final GraphemeWidth _widthOf;
  int? _width;
  String _text = '';
  final _paragraphs = <WrappedParagraph>[WrappedParagraph.empty];

  /// The row each paragraph starts on, plus the total row count at the end.
  var _rowStarts = <int>[0, 1];

  /// The offset each paragraph starts at, plus the text length at the end.
  var _offsetStarts = <int>[0, 0];

  /// The text being mapped.
  String get text => _text;

  /// The wrap width, or null when lines never wrap.
  int? get width => _width;

  set width(int? value) {
    if (_width == value) return;
    _width = value;
    _rewrapAll();
  }

  /// How many visual rows the text takes.
  int get visualLineCount => _rowStarts.last;

  /// Replaces the text with [text]; [changes], when it describes how the
  /// old text became the new one, limits the rewrap to the paragraphs it
  /// touches.
  void update(String text, [ChangeSet? changes]) {
    if (text == _text) return;
    if (changes == null || changes.length != _text.length) {
      _text = text;
      _rewrapAll();
      return;
    }
    var oldFrom = _text.length;
    var oldTo = 0;
    var newFrom = text.length;
    var newTo = 0;
    changes.iterChanges((fromA, toA, fromB, toB, inserted) {
      if (fromA < oldFrom) oldFrom = fromA;
      if (toA > oldTo) oldTo = toA;
      if (fromB < newFrom) newFrom = fromB;
      if (toB > newTo) newTo = toB;
    });
    final firstParagraph = _paragraphOf(oldFrom);
    final lastParagraph = _paragraphOf(oldTo);
    final regionStart = _offsetStarts[firstParagraph];
    final regionEnd = _paragraphEnd(text, newTo);
    _text = text;
    _paragraphs.replaceRange(
      firstParagraph,
      lastParagraph + 1,
      _wrapRegion(text.substring(regionStart, regionEnd)),
    );
    _rebuildPrefixSums();
  }

  /// The visual line at [row], clamped to the text.
  VisualLine lineAt(int row) {
    final clampedRow = row.clamp(0, visualLineCount - 1);
    final paragraphIndex = _paragraphOfRow(clampedRow);
    final paragraph = _paragraphs[paragraphIndex];
    final line = clampedRow - _rowStarts[paragraphIndex];
    final base = _offsetStarts[paragraphIndex];
    return VisualLine(
      row: clampedRow,
      start: base + paragraph.lineStart(line),
      end: base + paragraph.lineEnd(line),
    );
  }

  /// The visual line that [offset] falls on.
  VisualLine lineOf(int offset) {
    final paragraphIndex = _paragraphOf(offset);
    final paragraph = _paragraphs[paragraphIndex];
    final base = _offsetStarts[paragraphIndex];
    final line = paragraph.lineOf(offset - base);
    return VisualLine(
      row: _rowStarts[paragraphIndex] + line,
      start: base + paragraph.lineStart(line),
      end: base + paragraph.lineEnd(line),
    );
  }

  /// The row and column where [offset] is drawn.
  EditorCell offsetToCell(int offset) {
    final line = lineOf(offset);
    final column = cellWidth(_text.substring(line.start, offset), _widthOf);
    return EditorCell(row: line.row, column: column);
  }

  /// The grapheme boundary nearest to [cell]: a column past the end of
  /// the row lands at the row's end, and one inside a wide character on
  /// whichever side is closer.
  int cellToOffset(EditorCell cell) {
    final line = lineAt(cell.row);
    var column = 0;
    var offset = line.start;
    for (final grapheme in _text.substring(line.start, line.end).characters) {
      final graphemeWidth = _widthOf(grapheme);
      if (column + graphemeWidth / 2 > cell.column) break;
      column += graphemeWidth;
      offset += grapheme.length;
    }
    return offset;
  }

  /// The offset on [row] nearest to [column], for vertical motion that
  /// keeps a target column.
  int offsetAtColumn(int row, int column) {
    final line = lineAt(row);
    var width = 0;
    var offset = line.start;
    for (final grapheme in _text.substring(line.start, line.end).characters) {
      final graphemeWidth = _widthOf(grapheme);
      if (width + graphemeWidth > column) break;
      width += graphemeWidth;
      offset += grapheme.length;
    }
    return offset;
  }

  /// The text of every row in `[firstRow, firstRow + count)`.
  List<VisualLine> linesInRange(int firstRow, int count) => [
    for (
      var row = firstRow;
      row < firstRow + count && row < visualLineCount;
      row++
    )
      lineAt(row),
  ];

  void _rewrapAll() {
    _paragraphs
      ..clear()
      ..addAll(_wrapRegion(_text));
    _rebuildPrefixSums();
  }

  List<WrappedParagraph> _wrapRegion(String region) => [
    for (final paragraph in region.split('\n'))
      WrappedParagraph.wrap(paragraph, _width, _widthOf),
  ];

  void _rebuildPrefixSums() {
    final rows = <int>[0];
    final offsets = <int>[0];
    for (final paragraph in _paragraphs) {
      rows.add(rows.last + paragraph.lineCount);
      offsets.add(offsets.last + paragraph.text.length + 1);
    }
    offsets[offsets.length - 1] = _text.length;
    _rowStarts = rows;
    _offsetStarts = offsets;
  }

  /// The paragraph containing [offset]; an offset on a newline belongs to
  /// the paragraph before it.
  int _paragraphOf(int offset) => _bisect(_offsetStarts, offset);

  int _paragraphOfRow(int row) => _bisect(_rowStarts, row);

  /// The last index whose start is at or before [value].
  static int _bisect(List<int> starts, int value) {
    var low = 0;
    var high = starts.length - 2;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (starts[middle] <= value) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  static int _paragraphEnd(String text, int offset) {
    final newline = text.indexOf('\n', offset);
    return newline < 0 ? text.length : newline;
  }
}
