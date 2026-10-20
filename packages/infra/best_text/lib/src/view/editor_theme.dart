import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/scope_map.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart'
    show Color, FontStyle, FontWeight, TextDecoration, TextStyle;

/// The styles the editor paints decorations with.
///
/// [highlight] maps theme scopes, flat or dotted, to styles; a dotted scope
/// with no entry falls back segment by segment to a broader one.
@immutable
final class EditorTheme {
  /// A theme colouring syntax with [highlight], chips with [chip], tokens
  /// under edit with [draft] and each remote actor's cursor and selection
  /// with its entry in [remote], or [remoteFallback] when it has none.
  const EditorTheme({
    this.highlight = const {},
    this.chip = const TextStyle(
      fontWeight: FontWeight.bold,
      decoration: TextDecoration.underline,
    ),
    this.draft = const TextStyle(fontStyle: FontStyle.italic),
    this.remote = const {},
    this.remoteFallback = const TextStyle(decoration: TextDecoration.underline),
  });

  /// Colours nothing but chips and drafts.
  static const plain = EditorTheme();

  /// Theme scope to style.
  final Map<String, TextStyle> highlight;

  /// The style of a resolved token.
  final TextStyle chip;

  /// The style of the token being typed.
  final TextStyle draft;

  /// The style of each remote actor's cursor and selection, by actor id.
  final Map<String, TextStyle> remote;

  /// The style of a remote actor [remote] has no entry for.
  final TextStyle remoteFallback;

  /// The style [actor]'s cursor and selection are painted with.
  TextStyle remoteStyle(Actor actor) => remote[actor.id] ?? remoteFallback;

  /// The style for the highlighter scope [scope], or null when the theme
  /// has nothing for it or anything broader.
  TextStyle? highlightStyle(String scope) {
    var key = themeScopeFor(scope);
    while (true) {
      final style = highlight[key];
      if (style != null) return style;
      final dot = key.lastIndexOf('.');
      if (dot < 0) return null;
      key = key.substring(0, dot);
    }
  }

  /// [base] with every kind in [kinds] laid over it in order, selection
  /// painted in [selectionColor] and [onSelectionColor].
  TextStyle resolve(
    List<DecorationKind> kinds, {
    required TextStyle base,
    required Color selectionColor,
    required Color onSelectionColor,
  }) {
    var style = base;
    for (final kind in kinds) {
      style = switch (kind) {
        HighlightMark(:final scope) => style.merge(highlightStyle(scope)),
        TokenMark(state: Chip()) => style.merge(chip),
        TokenMark(state: Draft()) => style.merge(draft),
        TokenMark(state: Plain()) => style,
        RemoteMark(:final actor) => style.merge(remoteStyle(actor)),
        SelectionMark() => style.copyWith(
          color: onSelectionColor,
          backgroundColor: selectionColor,
        ),
      };
    }
    return style;
  }
}
