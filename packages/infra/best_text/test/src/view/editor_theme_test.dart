import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:best_text/src/view/editor_theme.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const theme = EditorTheme(
  highlight: {
    'keyword': TextStyle(color: Colors.magenta),
    'title': TextStyle(color: Colors.green),
    'built_in': TextStyle(color: Colors.cyan),
  },
  chip: TextStyle(backgroundColor: Colors.blue),
  draft: TextStyle(color: Colors.gray),
);

void main() {
  group('EditorTheme', () {
    test('looks a scope up through the scope map and dotted fallback', () {
      expect(theme.highlightStyle('keyword')?.color, Colors.magenta);
      expect(theme.highlightStyle('type.builtin')?.color, Colors.cyan);
      expect(theme.highlightStyle('function')?.color, Colors.green);
      expect(theme.highlightStyle('comment'), isNull);
    });

    test('lays kinds over the base style in order', () {
      const base = TextStyle(fontWeight: FontWeight.bold);
      final style = theme.resolve(
        const [
          HighlightMark('keyword'),
          TokenMark(Plain()),
          TokenMark(Chip()),
          TokenMark(Draft()),
          SelectionMark(),
        ],
        base: base,
        selectionColor: Colors.white,
        onSelectionColor: Colors.black,
      );
      expect(style.fontWeight, FontWeight.bold);
      expect(style.backgroundColor, Colors.white);
      expect(style.color, Colors.black);
      final draft = theme.resolve(
        const [HighlightMark('keyword'), TokenMark(Draft())],
        base: base,
        selectionColor: Colors.white,
        onSelectionColor: Colors.black,
      );
      expect(draft.color, Colors.gray);
      final chip = theme.resolve(
        const [TokenMark(Chip())],
        base: base,
        selectionColor: Colors.white,
        onSelectionColor: Colors.black,
      );
      expect(chip.backgroundColor, Colors.blue);
    });

    test('styles remote actors by entry or by the fallback', () {
      const theme = EditorTheme(
        remote: {'ai': TextStyle(color: Colors.green)},
      );
      expect(theme.remoteStyle(const Actor('ai')).color, Colors.green);
      expect(
        theme.remoteStyle(const Actor('other')),
        const TextStyle(decoration: TextDecoration.underline),
      );
      expect(
        theme
            .resolve(
              const [RemoteMark(Actor('ai'))],
              base: const TextStyle(),
              selectionColor: Colors.blue,
              onSelectionColor: Colors.white,
            )
            .color,
        Colors.green,
      );
    });

    test('the plain theme styles chips and drafts only', () {
      expect(EditorTheme.plain.highlightStyle('keyword'), isNull);
      expect(EditorTheme.plain.chip.fontWeight, FontWeight.bold);
      expect(EditorTheme.plain.draft.fontStyle, FontStyle.italic);
    });
  });
}
