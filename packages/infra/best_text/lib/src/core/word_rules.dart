import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:characters/characters.dart';

/// Where a forward word jump stops.
enum WordJump {
  /// The end of the current word, as readline and macOS or Linux shells do.
  endOfWord,

  /// The start of the next word, as Windows and PSReadLine do.
  startOfNextWord,
}

enum _GraphemeKind { word, whitespace, other }

/// Word semantics shared by motion, selection and deletion, walking the
/// text one grapheme at a time.
///
/// A word is a run of letters, digits or underscores, judged by the first
/// code point of each grapheme; whitespace, punctuation and symbols
/// separate words.
final class WordRules {
  /// Rules whose forward jumps follow [jump].
  const WordRules(this.jump);

  /// Where a forward jump lands.
  final WordJump jump;

  static final _wordCharacter = RegExp(r'^[\p{L}\p{N}_]', unicode: true);
  static final _whitespace = RegExp(r'^\s');

  /// True when [grapheme] belongs to a word.
  static bool isWordCharacter(String grapheme) =>
      _wordCharacter.hasMatch(grapheme);

  /// The run under [offset] as one unit: a word, a stretch of whitespace or
  /// a stretch of punctuation. Empty text yields an empty range at 0.
  static SelectionRange rangeAt(String text, int offset) {
    if (text.isEmpty) return const SelectionRange.cursor(0);
    final anchor = text.snapToGrapheme(
      offset.clamp(0, text.length),
      Bias.before,
    );
    final start = anchor >= text.length
        ? text.previousGraphemeBoundary(anchor)
        : anchor;
    final kind = _kindOf(text.graphemeAt(start));
    final from = _walkBack(
      text,
      start,
      (grapheme) => _kindOf(grapheme) == kind,
    );
    final to = _walkForward(
      text,
      start,
      (grapheme) => _kindOf(grapheme) == kind,
    );
    return SelectionRange(anchor: from, head: to);
  }

  /// The paragraph under [offset]: the text between the surrounding
  /// newlines, without them.
  static SelectionRange paragraphAt(String text, int offset) {
    final anchor = offset.clamp(0, text.length);
    final start = anchor == 0 ? 0 : text.lastIndexOf('\n', anchor - 1) + 1;
    final newline = text.indexOf('\n', anchor);
    return SelectionRange(
      anchor: start,
      head: newline < 0 ? text.length : newline,
    );
  }

  static _GraphemeKind _kindOf(String grapheme) {
    if (_wordCharacter.hasMatch(grapheme)) return _GraphemeKind.word;
    if (_whitespace.hasMatch(grapheme)) return _GraphemeKind.whitespace;
    return _GraphemeKind.other;
  }

  /// The start of the word at or before [offset].
  int previousStart(String text, int offset) {
    final wordEnd = _walkBack(
      text,
      offset,
      (grapheme) => !isWordCharacter(grapheme),
    );
    return _walkBack(text, wordEnd, isWordCharacter);
  }

  /// Where a forward jump from [offset] lands, per [jump].
  int nextStop(String text, int offset) => switch (jump) {
    WordJump.endOfWord => _walkForward(
      text,
      _walkForward(text, offset, (grapheme) => !isWordCharacter(grapheme)),
      isWordCharacter,
    ),
    WordJump.startOfNextWord => _walkForward(
      text,
      _walkForward(text, offset, isWordCharacter),
      (grapheme) => !isWordCharacter(grapheme),
    ),
  };

  /// The boundary before the last run of graphemes ending at [offset] that
  /// satisfy [keepGoing].
  static int _walkBack(
    String text,
    int offset,
    bool Function(String) keepGoing,
  ) {
    final cluster = CharacterRange.at(
      text,
      text.snapToGrapheme(offset, Bias.before),
    );
    while (cluster.moveBack()) {
      if (!keepGoing(cluster.current)) {
        return cluster.stringBeforeLength + cluster.current.length;
      }
    }
    return 0;
  }

  /// The boundary after the run of graphemes starting at [offset] that
  /// satisfy [keepGoing].
  static int _walkForward(
    String text,
    int offset,
    bool Function(String) keepGoing,
  ) {
    final cluster = CharacterRange.at(
      text,
      text.snapToGrapheme(offset, Bias.after),
    );
    while (cluster.moveNext()) {
      if (!keepGoing(cluster.current)) return cluster.stringBeforeLength;
    }
    return text.length;
  }
}
