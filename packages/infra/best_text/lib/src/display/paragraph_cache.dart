import 'package:best_text/src/core/string_rules.dart';
import 'package:characters/characters.dart';

/// One paragraph (the text between newlines) wrapped at a width: where
/// each visual line starts and ends, measured once and kept.
final class WrappedParagraph {
  WrappedParagraph._(this.text, this.lineStarts);

  /// [text] wrapped to [width] cells under [widthOf]; a width of null
  /// never wraps.
  factory WrappedParagraph.wrap(
    String text,
    int? width,
    GraphemeWidth widthOf,
  ) {
    if (text.isEmpty || width == null) {
      return WrappedParagraph._(text, const [0]);
    }
    return WrappedParagraph._(text, _wrap(text, width, widthOf));
  }

  /// No text, on one line.
  static final empty = WrappedParagraph._('', const [0]);

  /// The paragraph's text, without its newline.
  final String text;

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
  /// around zero-width spaces and between CJK characters, and inside a
  /// word only when it is wider than a whole line.
  static List<int> _wrap(String text, int width, GraphemeWidth widthOf) {
    final wrapper = _Wrapper(width, widthOf);
    _words(text).forEach(wrapper.add);
    return wrapper.starts;
  }

  /// Splits [text] into words at break opportunities; each space is its
  /// own word so it can sit at the end of a line.
  static Iterable<String> _words(String text) sync* {
    final current = StringBuffer();
    String? previous;
    for (final grapheme in text.characters) {
      if (_canBreakBetween(previous, grapheme)) {
        if (current.isNotEmpty) {
          yield current.toString();
          current.clear();
        }
      }
      current.write(grapheme);
      previous = grapheme;
    }
    if (current.isNotEmpty) yield current.toString();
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

/// Lays words onto lines one at a time.
final class _Wrapper {
  _Wrapper(this.width, this.widthOf);

  final int width;
  final GraphemeWidth widthOf;
  final starts = <int>[0];
  var _lineWidth = 0;
  var _lineHasContent = false;
  var _offset = 0;

  void add(String word) {
    final wordWidth = cellWidth(word, widthOf);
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

  /// Breaks a word wider than a line into line-sized parts, one grapheme
  /// at a time, so no cluster is ever split.
  void _breakLongWord(String word) {
    var partWidth = 0;
    var partStart = _offset;
    for (final grapheme in word.characters) {
      final graphemeWidth = widthOf(grapheme);
      if (partWidth + graphemeWidth > width && _offset > partStart) {
        starts.add(_offset);
        partStart = _offset;
        partWidth = 0;
      }
      partWidth += graphemeWidth;
      _offset += grapheme.length;
    }
    _lineWidth = partWidth;
  }
}
