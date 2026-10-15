import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// The glyphs the chrome draws bare: the brand heart, settings, the copy
/// mark and the guard shield.
const List<String> _chromeGlyphs = ['♥', '⚙', '⧉', '⛨'];

void main() {
  tearDown(() => UnicodeWidth.setMethodForTesting(null));

  for (final glyph in _chromeGlyphs) {
    group('U+${glyph.runes.single.toRadixString(16).toUpperCase()} $glyph', () {
      test('is one cell under both width methods', () {
        expect(UnicodeWidth.stringWidth(glyph), 1);
        UnicodeWidth.setMethodForTesting(WidthMethod.legacy);
        expect(UnicodeWidth.stringWidth(glyph), 1);
      });

      test('becomes two cells behind a variation selector', () {
        // Emoji presentation widens the glyph, so the chrome never appends
        // U+FE0F to it.
        expect(UnicodeWidth.stringWidth('$glyph️'), 2);
      });
    });
  }
}
