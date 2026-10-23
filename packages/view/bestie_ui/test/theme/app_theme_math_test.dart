import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const RoleColors _grey = RoleColors(
  text: Color(0x333333),
  subtle: Color(0xEEEEEE),
  subtleStrong: Color(0xDDDDDD),
  border: Color(0x999999),
  solid: Color(0x4D4D4D),
  onSolid: Color(0xFFFFFF),
);

/// An achromatic palette, so the slot colours can only differ by luminance.
final AppThemeData _monochrome = AppThemeData(
  name: 'Monochrome',
  brightness: Brightness.light,
  ambient: AmbientEffect.none,
  surfaceSunken: const Color(0xFFFFFF),
  surfaceBase: const Color(0xF8F8F8),
  surfaceRaised: const Color(0xF0F0F0),
  surfaceOverlay: const Color(0xE0E0E0),
  surfaceHover: const Color(0xE8E8E8),
  surfaceSelected: const Color(0xDDDDDD),
  surfaceChrome: const Color(0xE4E4E4),
  surfaceChip: const Color(0xDCDCDC),
  surfaceChipHover: const Color(0xD0D0D0),
  surfaceRaisedHover: const Color(0xE6E6E6),
  surfaceInspector: const Color(0xF0F0F0),
  surfaceInspectorWell: const Color(0xE8E8E8),
  surfaceCard: const Color(0xFFFFFF),
  surfaceCardFocus: const Color(0xF4F4F4),
  borderSubtle: const Color(0xCCCCCC),
  border: const Color(0xB3B3B3),
  borderStrong: const Color(0x999999),
  borderFocus: const Color(0x000000),
  text: const Color(0x000000),
  textSecondary: const Color(0x333333),
  textMuted: const Color(0x595959),
  textFaint: const Color(0x808080),
  textDisabled: const Color(0x999999),
  accent: _grey,
  info: _grey,
  success: _grey,
  warning: _grey,
  danger: _grey,
  special: _grey,
  dimAlpha: 77,
);

void main() {
  group('AppThemeData.math', () {
    test('gives symbols a four-slot cycle drawn from the palette', () {
      expect(appThemeDefault.math.slotStyles.map((s) => s.color), [
        appThemeDefault.accent.text,
        appThemeDefault.info.text,
        appThemeDefault.success.text,
        appThemeDefault.special.text,
      ]);
    });

    test('colours by identifier', () {
      expect(appThemeDefault.math.tagger, same(tagSymbols));
    });

    test('paints only slotted cells', () {
      // Operators, delimiters and bars keep the surrounding style: colour is
      // spent on symbols alone.
      expect(appThemeDefault.math.styleFor(null), isNull);
      expect(appThemeDefault.math.styleFor(0), isNotNull);
    });

    test('derives an equal theme every time it is asked', () {
      // Derived fresh per build, so it has to compare by value: an instance
      // that merely looks new would invalidate MarkdownView's parse cache on
      // every frame.
      expect(appThemeDefault.math, appThemeDefault.math);
      expect(
        appThemeDefault.math.hashCode,
        appThemeDefault.math.hashCode,
      );
    });

    test('derives a distinct theme per app theme', () {
      expect(appThemeDefault.math, isNot(appThemes['Neo']!.math));
    });

    test('every built-in theme gets four usable slot colours', () {
      for (final theme in appThemes.values) {
        expect(theme.math.slotStyles, hasLength(4), reason: theme.name);
        expect(
          theme.math.slotStyles.every((s) => s.color != null),
          isTrue,
          reason: theme.name,
        );
      }
    });

    test('a monochrome app theme degrades to greys, not hues', () {
      // The right degradation, and it needs no special case: the slots just
      // resolve through a palette that has no colour in it. Symbols are then
      // told apart by luminance alone, or not at all.
      for (final style in _monochrome.math.slotStyles) {
        final color = style.color!;
        expect(
          {color.red, color.green, color.blue},
          hasLength(1),
          reason: 'expected an achromatic slot, got $color',
        );
      }
    });
  });
}
