import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:meta/meta.dart';

/// The outcome of applying a change set to a document.
sealed class ApplyResult {
  const ApplyResult();
}

/// The change set applied and produced [document].
final class Applied extends ApplyResult {
  /// The change set produced [document].
  const Applied(this.document);

  /// The document after the change set.
  final EditorDocument document;
}

/// The change set was made against a document of another length.
final class ChangeRejected extends ApplyResult {
  /// A change set for [expectedLength] met a document of [actual].
  const ChangeRejected({required this.expectedLength, required this.actual});

  /// The length the change set was made against.
  final int expectedLength;

  /// The length of the document it was applied to.
  final int actual;
}

/// The text and the selection: the editor's whole persistent state.
@immutable
final class EditorDocument {
  /// A document of [text] with [selection], or the cursor at its end.
  EditorDocument({required this.text, Selection? selection})
    : selection = (selection ?? Selection.cursor(text.length))
          .clampTo(text.length)
          .snapToGraphemes(text);

  /// An empty document with the cursor at its start.
  EditorDocument.empty() : this(text: '');

  /// The text, with `\n` line endings.
  final String text;

  /// Where the cursor and any selected spans are, always on grapheme
  /// boundaries of [text].
  final Selection selection;

  /// The number of UTF-16 code units in [text].
  int get length => text.length;

  /// The text the main range covers; empty when the selection is collapsed.
  String get selectedText =>
      text.substring(selection.main.start, selection.main.end);

  /// This document with [changes] applied. The selection becomes
  /// [selection] when given and otherwise follows the text.
  ApplyResult apply(ChangeSet changes, {Selection? selection}) {
    if (changes.length != text.length) {
      return ChangeRejected(
        expectedLength: changes.length,
        actual: text.length,
      );
    }
    return Applied(
      EditorDocument(
        text: changes.apply(text),
        selection: selection ?? this.selection.map(changes),
      ),
    );
  }

  /// This document with another [selection].
  EditorDocument withSelection(Selection selection) =>
      EditorDocument(text: text, selection: selection);

  @override
  bool operator ==(Object other) =>
      other is EditorDocument &&
      other.text == text &&
      other.selection == selection;

  @override
  int get hashCode => Object.hash(text, selection);

  @override
  String toString() => 'EditorDocument(${text.length} chars, $selection)';
}
