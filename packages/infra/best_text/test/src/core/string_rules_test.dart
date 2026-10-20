import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:test/test.dart';

import '../../support/random_edits.dart';

void main() {
  const text = 'a😀é👨‍👩‍👧b';
  const boundaries = [0, 1, 3, 4, 12, 13];

  group('GraphemeBoundaries', () {
    test('knows every boundary of a mixed string', () {
      for (var offset = 0; offset <= text.length; offset++) {
        expect(
          text.isGraphemeBoundary(offset),
          boundaries.contains(offset),
          reason: '$offset',
        );
      }
      expect(''.isGraphemeBoundary(0), isTrue);
    });

    test('snaps an offset inside a cluster to either side', () {
      expect(text.snapToGrapheme(2, Bias.before), 1);
      expect(text.snapToGrapheme(2, Bias.after), 3);
      expect(text.snapToGrapheme(7, Bias.before), 4);
      expect(text.snapToGrapheme(7, Bias.after), 12);
      expect(text.snapToGrapheme(3, Bias.after), 3);
      expect(text.snapToGrapheme(99, Bias.before), 13);
      expect(text.snapToGrapheme(-5, Bias.after), 0);
    });

    test('steps forward and backward by whole clusters', () {
      expect(text.nextGraphemeBoundary(0), 1);
      expect(text.nextGraphemeBoundary(1), 3);
      expect(text.nextGraphemeBoundary(2), 3);
      expect(text.nextGraphemeBoundary(4), 12);
      expect(text.nextGraphemeBoundary(13), 13);
      expect(text.previousGraphemeBoundary(13), 12);
      expect(text.previousGraphemeBoundary(12), 4);
      expect(text.previousGraphemeBoundary(7), 4);
      expect(text.previousGraphemeBoundary(3), 1);
      expect(text.previousGraphemeBoundary(0), 0);
    });

    test('reads the cluster at an offset', () {
      expect(text.graphemeAt(1), '😀');
      expect(text.graphemeAt(2), '😀');
      expect(text.graphemeAt(4), '👨‍👩‍👧');
      expect(text.graphemeAt(12), 'b');
      expect(text.graphemeAt(13), '');
    });

    test('never splits a cluster on random text', () {
      final edits = RandomEdits(3);
      for (var round = 0; round < 300; round++) {
        final sample = edits.text(maxLength: 20);
        for (var offset = 0; offset <= sample.length; offset++) {
          final next = sample.nextGraphemeBoundary(offset);
          final previous = sample.previousGraphemeBoundary(offset);
          expect(sample.isGraphemeBoundary(next), isTrue);
          expect(sample.isGraphemeBoundary(previous), isTrue);
          expect(next, greaterThanOrEqualTo(offset));
          expect(previous, lessThanOrEqualTo(offset));
          for (final bias in Bias.values) {
            expect(
              sample.isGraphemeBoundary(sample.snapToGrapheme(offset, bias)),
              isTrue,
            );
          }
        }
      }
    });
  });

  test('cellWidth sums grapheme widths', () {
    expect(cellWidth('ab界', (grapheme) => grapheme == '界' ? 2 : 1), 4);
    expect(cellWidth('', (grapheme) => 1), 0);
  });

  group('cleanPaste', () {
    test('normalises line endings', () {
      expect(
        (cleanPaste('a\r\nb\rc\n', singleLine: false) as Pasted).text,
        'a\nb\nc\n',
      );
    });

    test('turns newlines into spaces for single-line fields', () {
      expect((cleanPaste('a\r\n\nb', singleLine: true) as Pasted).text, 'a b');
    });

    test('strips escapes and controls but keeps tabs', () {
      const dirty =
          '\u001b[31mred\u001b[0m\u0007\ttab\u001b]0;title\u0007\u001bMx\u007f';
      expect(
        (cleanPaste(dirty, singleLine: false) as Pasted).text,
        'red\ttabx',
      );
    });

    test('reports when nothing survives', () {
      expect(
        cleanPaste('\u001b[0m\u0000', singleLine: false),
        isA<NothingToPaste>(),
      );
      expect(cleanPaste('', singleLine: true), isA<NothingToPaste>());
    });
  });
}
