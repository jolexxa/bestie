import 'package:best_text/src/core/change_set.dart';
import 'package:characters/characters.dart';

/// Measures one grapheme cluster in terminal cells.
typedef GraphemeWidth = int Function(String grapheme);

/// Grapheme-aware positions in a string of UTF-16 code units.
///
/// Every offset the editor produces is a boundary between grapheme
/// clusters, so a surrogate pair, a combining sequence, a joined emoji or a
/// flag is never split.
extension GraphemeBoundaries on String {
  /// True when [offset] sits between two grapheme clusters, or at an end.
  bool isGraphemeBoundary(int offset) {
    if (offset <= 0 || offset >= length) return true;
    return CharacterRange.at(this, offset).current.isEmpty;
  }

  /// The boundary at or after [offset] ([Bias.after]) or at or before it.
  int snapToGrapheme(int offset, Bias bias) {
    final clamped = offset.clamp(0, length);
    final cluster = CharacterRange.at(this, clamped);
    if (cluster.current.isEmpty) return clamped;
    return bias == Bias.before
        ? cluster.stringBeforeLength
        : cluster.stringBeforeLength + cluster.current.length;
  }

  /// The boundary after the grapheme at [offset], or [offset] at the end.
  int nextGraphemeBoundary(int offset) {
    final clamped = offset.clamp(0, length);
    if (clamped >= length) return length;
    final cluster = CharacterRange.at(this, clamped);
    if (cluster.current.isEmpty) cluster.moveNext();
    return cluster.stringBeforeLength + cluster.current.length;
  }

  /// The boundary before the grapheme ending at [offset], or 0 at the start.
  int previousGraphemeBoundary(int offset) {
    final clamped = offset.clamp(0, length);
    if (clamped <= 0) return 0;
    final cluster = CharacterRange.at(this, clamped);
    if (cluster.current.isEmpty) cluster.moveBack();
    return cluster.stringBeforeLength;
  }

  /// The grapheme cluster at [offset], or an empty string at the end. An
  /// offset inside a cluster yields that cluster.
  String graphemeAt(int offset) {
    final clamped = offset.clamp(0, length);
    if (clamped >= length) return '';
    final cluster = CharacterRange.at(this, clamped);
    if (cluster.current.isEmpty) cluster.moveNext();
    return cluster.current;
  }
}

/// The total width of [text] in cells under [widthOf].
int cellWidth(String text, GraphemeWidth widthOf) {
  var total = 0;
  for (final grapheme in text.characters) {
    total += widthOf(grapheme);
  }
  return total;
}

/// Text that may enter the editor from the clipboard.
sealed class PasteResult {
  const PasteResult();
}

/// The cleaned text to insert.
final class Pasted extends PasteResult {
  /// The editor inserts [text].
  const Pasted(this.text);

  /// The text after line endings, controls and escapes are removed.
  final String text;
}

/// Nothing survived cleaning.
final class NothingToPaste extends PasteResult {
  /// Nothing to insert.
  const NothingToPaste();
}

final _escapeSequence = RegExp(
  r'\u001b(?:\[[0-?]*[ -/]*[@-~]|\][^\u0007\u001b]*(?:\u0007|\u001b\\)|[@-Z\\-_])',
);
final _controlCharacter = RegExp(
  r'[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]',
);

/// Cleans [text] for insertion: `\r\n` and `\r` become `\n`, ANSI escapes
/// and C0 controls other than tab and newline are dropped, and a
/// [singleLine] field turns each run of newlines into one space.
PasteResult cleanPaste(String text, {required bool singleLine}) {
  var cleaned = text
      .replaceAll(_escapeSequence, '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(_controlCharacter, '');
  if (singleLine) cleaned = cleaned.replaceAll(RegExp(r'\n+'), ' ');
  return cleaned.isEmpty ? const NothingToPaste() : Pasted(cleaned);
}
