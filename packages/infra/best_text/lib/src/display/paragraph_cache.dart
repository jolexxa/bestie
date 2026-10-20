import 'package:best_text/src/core/string_rules.dart';
import 'package:best_text/src/display/chip_map.dart';

/// One paragraph (the text between newlines) wrapped at a width: where
/// each visual line starts and ends, measured once and kept.
final class WrappedParagraph {
  WrappedParagraph._(this.text, this.chips, this.lineStarts);

  /// [text] wrapped to [width] cells under [widthOf], each span in
  /// [chips] kept whole at its own width; a width of null never wraps.
  factory WrappedParagraph.wrap(
    String text,
    int? width,
    GraphemeWidth widthOf, {
    ChipMap? chips,
  }) {
    final pills = chips ?? ChipMap.none;
    if (text.isEmpty || width == null) {
      return WrappedParagraph._(text, pills, const [0]);
    }
    return WrappedParagraph._(text, pills, _wrap(text, width, widthOf, pills));
  }

  /// No text, on one line.
  static final empty = WrappedParagraph._('', ChipMap.none, const [0]);

  /// The paragraph's text, without its newline.
  final String text;

  /// The pills the paragraph was wrapped with, in paragraph offsets.
  final ChipMap chips;

  /// The offset within [text] where each visual line starts; the first
  /// is always 0.
  final List<int> lineStarts;

  /// How many visual lines the paragraph takes.
  int get lineCount => lineStarts.length;

  /// The text of visual line [line].
  String lineText(int line) => text.substring(lineStart(line), lineEnd(line));

  /// Where visual line [line] starts within [text].
  int lineStart(int line) => lineStarts[line];

  /// Where visual line [line] ends within [text], exclusive.
  int lineEnd(int line) =>
      line + 1 < lineStarts.length ? lineStarts[line + 1] : text.length;

  /// The visual line that [offset] within [text] falls on. An offset at a
  /// wrap point belongs to the line that starts there.
  int lineOf(int offset) {
    var low = 0;
    var high = lineStarts.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (lineStarts[middle] <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  /// Greedy word wrap, breaking at spaces, after hyphens and slashes,
  /// around zero-width spaces, between CJK characters and on either side
  /// of a pill, and inside a word only when it is wider than a whole line.
  static List<int> _wrap(
    String text,
    int width,
    GraphemeWidth widthOf,
    ChipMap chips,
  ) {
    final wrapper = _Wrapper(width);
    _words(text, chips, widthOf).forEach(wrapper.add);
    return wrapper.starts;
  }

  /// Splits [text] into words at break opportunities; each space is its
  /// own word so it can sit at the end of a line, and each pill is one
  /// word that never breaks.
  static Iterable<_Word> _words(
    String text,
    ChipMap chips,
    GraphemeWidth widthOf,
  ) sync* {
    var current = <DisplayUnit>[];
    String? previous;
    for (final unit in displayUnits(text, 0, text.length, chips, widthOf)) {
      switch (unit) {
        case PillUnit():
          if (current.isNotEmpty) yield _Word(current);
          yield _Word([unit]);
          current = [];
          previous = null;
        case GraphemeUnit():
          if (_canBreakBetween(previous, unit.text)) {
            if (current.isNotEmpty) yield _Word(current);
            current = [];
          }
          current.add(unit);
          previous = unit.text;
      }
    }
    if (current.isNotEmpty) yield _Word(current);
  }

  static bool _canBreakBetween(String? previous, String next) {
    if (previous == null) return false;
    if (next == ' ' || previous == ' ') return true;
    if (previous == '-' || previous == '/') return true;
    if (previous == '​' || next == '​') return true;
    return _isCjk(previous) && _isCjk(next);
  }

  static bool _isCjk(String grapheme) {
    final rune = grapheme.runes.first;
    return (rune >= 0x4E00 && rune <= 0x9FFF) ||
        (rune >= 0x3400 && rune <= 0x4DBF) ||
        (rune >= 0x20000 && rune <= 0x2A6DF) ||
        (rune >= 0x3040 && rune <= 0x309F) ||
        (rune >= 0x30A0 && rune <= 0x30FF) ||
        (rune >= 0xAC00 && rune <= 0xD7AF);
  }
}

/// A run of units the wrap keeps together when it can.
final class _Word {
  _Word(this.units);

  final List<DisplayUnit> units;

  int get length => units.fold(0, (total, unit) => total + unit.length);

  int get width => units.fold(0, (total, unit) => total + unit.width);
}

/// Lays words onto lines one at a time.
final class _Wrapper {
  _Wrapper(this.width);

  final int width;
  final starts = <int>[0];
  var _lineWidth = 0;
  var _lineHasContent = false;
  var _offset = 0;

  void add(_Word word) {
    final wordWidth = word.width;
    if (_lineHasContent && _lineWidth + wordWidth <= width) {
      _lineWidth += wordWidth;
      _offset += word.length;
      return;
    }
    if (_lineHasContent) starts.add(_offset);
    _lineHasContent = true;
    if (wordWidth > width) {
      _breakLongWord(word);
    } else {
      _lineWidth = wordWidth;
      _offset += word.length;
    }
  }

  /// Breaks a word wider than a line into line-sized parts, one unit at
  /// a time, so no cluster or pill is ever split.
  void _breakLongWord(_Word word) {
    var partWidth = 0;
    var partStart = _offset;
    for (final unit in word.units) {
      if (partWidth + unit.width > width && _offset > partStart) {
        starts.add(_offset);
        partStart = _offset;
        partWidth = 0;
      }
      partWidth += unit.width;
      _offset += unit.length;
    }
    _lineWidth = partWidth;
  }
}
