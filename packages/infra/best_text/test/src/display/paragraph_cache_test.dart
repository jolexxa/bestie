import 'package:best_text/src/display/paragraph_cache.dart';
import 'package:nocterm/nocterm.dart'
    show TextLayoutConfig, TextLayoutEngine, UnicodeWidth;
import 'package:test/test.dart';

import '../../support/random_edits.dart';

int width(String grapheme) => UnicodeWidth.graphemeWidth(grapheme);

List<String> wrapped(String text, int? columns) {
  final paragraph = WrappedParagraph.wrap(text, columns, width);
  return [
    for (var line = 0; line < paragraph.lineCount; line++)
      paragraph.lineText(line),
  ];
}

List<String> reference(String text, int columns) => TextLayoutEngine.layout(
  text,
  TextLayoutConfig(maxWidth: columns, hangWhitespace: false),
).lines;

void main() {
  group('WrappedParagraph', () {
    test('keeps an empty or unwrapped paragraph on one line', () {
      expect(wrapped('', 10), ['']);
      expect(wrapped('hello world', null), ['hello world']);
      expect(wrapped('hello', 10), ['hello']);
    });

    test('wraps at spaces, hanging the space at the line end', () {
      expect(wrapped('hello wide world', 6), ['hello ', 'wide ', 'world']);
    });

    test('breaks after hyphens, slashes and between CJK', () {
      expect(wrapped('ab-cd/ef', 3), ['ab-', 'cd/', 'ef']);
      expect(wrapped('世界世界', 4), ['世界', '世界']);
    });

    test('breaks a word wider than a line by grapheme', () {
      expect(wrapped('abcdefg', 3), ['abc', 'def', 'g']);
      expect(wrapped('x 😀😀😀', 3), ['x ', '😀', '😀', '😀']);
    });

    test('finds the line of an offset', () {
      final paragraph = WrappedParagraph.wrap('hello wide world', 6, width);
      expect(paragraph.lineOf(0), 0);
      expect(paragraph.lineOf(5), 0);
      expect(paragraph.lineOf(6), 1);
      expect(paragraph.lineOf(10), 1);
      expect(paragraph.lineOf(11), 2);
      expect(paragraph.lineOf(16), 2);
      expect(paragraph.lineStart(2), 11);
      expect(paragraph.lineEnd(2), 16);
    });

    test(
      'matches the layout engine on random text that does not start a line '
      'with a zero-width word, which the engine drops',
      () {
        final edits = RandomEdits(5);
        for (var round = 0; round < 500; round++) {
          final text = edits.text(maxLength: 30).replaceAll('\n', ' ');
          if (text.isEmpty ||
              text.startsWith('\u0301') ||
              text.contains(' \u0301')) {
            continue;
          }
          final columns = 1 + edits.offset(8);
          expect(
            wrapped(text, columns),
            reference(text, columns),
            reason: '"$text" at $columns',
          );
        }
      },
    );
  });
}
