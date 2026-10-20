import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:best_text/src/display/chip_map.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' show UnicodeWidth;
import 'package:test/test.dart';

class _MockResolver extends Mock implements Resolver {}

int width(String grapheme) => UnicodeWidth.graphemeWidth(grapheme);

const at = Sigil('@');
const first = WidthOverride(span: Span(2, 5), label: ' ab ', width: 4);
const second = WidthOverride(span: Span(8, 10), label: ' c ', width: 3);

void main() {
  final chips = ChipMap(const [second, first]);

  group('ChipMap', () {
    test('keeps overrides in text order and finds them by offset', () {
      expect(chips.overrides, [first, second]);
      expect(chips.firstFrom(0), first);
      expect(chips.firstFrom(3), second);
      expect(chips.firstFrom(9), isNull);
      expect(ChipMap.none.firstFrom(0), isNull);
    });

    test('slices to a region in relative offsets', () {
      expect(chips.slice(1, 7).overrides, const [
        WidthOverride(span: Span(1, 4), label: ' ab ', width: 4),
      ]);
      expect(chips.slice(3, 20).overrides, const [
        WidthOverride(span: Span(5, 7), label: ' c ', width: 3),
      ]);
      expect(chips.slice(2, 9).overrides, const [
        WidthOverride(span: Span(0, 3), label: ' ab ', width: 4),
      ]);
    });

    test('compares by value', () {
      expect(chips, ChipMap(const [first, second]));
      expect(chips.hashCode, ChipMap(const [first, second]).hashCode);
      expect(chips, isNot(ChipMap(const [first])));
      expect(chips, isNot(ChipMap(const [first, first])));
      expect(chips.toString(), startsWith('ChipMap(['));
      expect(
        first,
        const WidthOverride(span: Span(2, 5), label: ' ab ', width: 4),
      );
      expect(
        first.hashCode,
        const WidthOverride(span: Span(2, 5), label: ' ab ', width: 4).hashCode,
      );
      expect(first, isNot(second));
      expect(first.toString(), 'WidthOverride(Span(2, 5), " ab ")');
    });

    test('makes a pill per chip with the glyph and a cut long body', () async {
      final resolver = _MockResolver();
      when(() => resolver.sigil).thenReturn(at);
      when(
        () => resolver.resolve('short'),
      ).thenAnswer((_) async => const Resolved(glyph: '📄'));
      when(
        () => resolver.resolve('a/very/long/path/to/some/deep/file.dart'),
      ).thenAnswer((_) async => const Resolved());
      when(
        () => resolver.resolve('nope'),
      ).thenAnswer((_) async => const Unknown());
      final tokens = Tokenizer(const [at]).tokenize(
        '@short @a/very/long/path/to/some/deep/file.dart @nope @short',
      );
      final cache = ResolutionCache([resolver]);
      tokens.forEach(cache.lookup);
      await Future<void>.delayed(Duration.zero);
      final source = TokenSource(
        tokens: tokens,
        cache: cache,
        underEdit: tokens.last.span,
      );
      final map = ChipMap.fromTokens(source, width);
      expect(map.overrides.map((override) => override.label), [
        ' 📄 short ',
        ' a/very/long/…p/file.dart ',
      ]);
      expect(map.overrides.first.width, 10);
      expect(map.overrides.last.width, ChipMap.bodyWidth + 2);
    });

    test('cuts a wide body so the ellipsis still fits', () {
      final resolver = _MockResolver();
      when(() => resolver.sigil).thenReturn(at);
      final body = '漢' * 30;
      when(
        () => resolver.resolve(body),
      ).thenAnswer((_) async => const Resolved());
      final tokens = Tokenizer(const [at]).tokenize('@$body');
      final cache = ResolutionCache([resolver])..lookup(tokens.single);
      return Future<void>.delayed(Duration.zero).then((_) {
        final map = ChipMap.fromTokens(
          TokenSource(tokens: tokens, cache: cache),
          width,
        );
        expect(
          map.overrides.single.width,
          lessThanOrEqualTo(ChipMap.bodyWidth + 2),
        );
        expect(map.overrides.single.label, contains('…'));
      });
    });
  });

  group('displayUnits', () {
    test('yields graphemes and pills in order', () {
      const text = 'ab@cd e@fg';
      final units = displayUnits(text, 0, text.length, chips, width).toList();
      expect(units, const [
        GraphemeUnit(start: 0, end: 1, text: 'a', width: 1),
        GraphemeUnit(start: 1, end: 2, text: 'b', width: 1),
        PillUnit(start: 2, end: 5, text: ' ab ', width: 4),
        GraphemeUnit(start: 5, end: 6, text: ' ', width: 1),
        GraphemeUnit(start: 6, end: 7, text: 'e', width: 1),
        GraphemeUnit(start: 7, end: 8, text: '@', width: 1),
        PillUnit(start: 8, end: 10, text: ' c ', width: 3),
      ]);
      expect(units[2].length, 3);
    });

    test('shows a pill cut by the window as its text', () {
      final units = displayUnits('ab@cd e', 0, 4, chips, width).toList();
      expect(units.map((unit) => unit.text).join(), 'ab@c');
      expect(units.every((unit) => unit is GraphemeUnit), isTrue);
    });

    test('units compare by kind and value', () {
      const grapheme = GraphemeUnit(start: 0, end: 1, text: 'a', width: 1);
      const pill = PillUnit(start: 0, end: 1, text: 'a', width: 1);
      expect(grapheme, isNot(pill));
      expect(grapheme.hashCode, isNot(pill.hashCode));
      expect(
        grapheme,
        const GraphemeUnit(start: 0, end: 1, text: 'a', width: 1),
      );
      expect(grapheme.toString(), 'DisplayUnit(0..1 "a" w1)');
    });
  });
}
