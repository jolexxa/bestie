import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// Every derived token, by name.
extension on AppThemeData {
  Map<String, Color> get tokens => {
    'surface-base': surfaceBase,
    'surface-sunken': surfaceSunken,
    'surface-inspector': surfaceInspector,
    'surface-inspector-well': surfaceInspectorWell,
    'surface-raised': surfaceRaised,
    'surface-raised-hover': surfaceRaisedHover,
    'surface-card': surfaceCard,
    'surface-card-focus': surfaceCardFocus,
    'surface-hover': surfaceHover,
    'surface-chrome': surfaceChrome,
    'surface-overlay': surfaceOverlay,
    'surface-selected': surfaceSelected,
    'surface-chip': surfaceChip,
    'surface-chip-hover': surfaceChipHover,
    'text': text,
    'text-secondary': textSecondary,
    'text-muted': textMuted,
    'text-faint': textFaint,
    'text-disabled': textDisabled,
    'border-subtle': borderSubtle,
    'border': border,
    'border-strong': borderStrong,
    'border-focus': borderFocus,
    for (final MapEntry(key: name, value: role) in {
      'accent': accent,
      'info': info,
      'success': success,
      'warning': warning,
      'danger': danger,
      'special': special,
    }.entries) ...{
      '$name-text': role.text,
      '$name-subtle': role.subtle,
      '$name-subtle-strong': role.subtleStrong,
      '$name-border': role.border,
      '$name-solid': role.solid,
      '$name-on-solid': role.onSolid,
    },
  };
}

ThemeSeed _seed({
  Color ground = const Color(0x10101E),
  Color ink = const Color(0xE6E7F0),
  Color accent = const Color(0xAC70FF),
  double temperature = 1,
  ThemeRole selectionRole = ThemeRole.accent,
  bool lift = true,
  bool grayscale = false,
}) => ThemeSeed(
  name: 'Fake',
  ground: ground,
  ink: ink,
  accent: accent,
  info: const Color(0x00C1E5),
  success: const Color(0x00CC5A),
  warning: const Color(0xECA300),
  danger: const Color(0xFF948D),
  special: const Color(0xFF8BD0),
  temperature: temperature,
  selectionRole: selectionRole,
  lift: lift,
  grayscale: grayscale,
);

double _lightness(Color color) => color.oklab.l * 100;

void main() {
  group('AppThemeData.derive', () {
    test('lifts a dim dark ground to the floor', () {
      final theme = AppThemeData.derive(_seed());
      expect(theme.brightness, Brightness.dark);
      expect(_lightness(theme.surfaceBase), closeTo(21.5, 0.3));
    });

    test('leaves a ground alone when the seed opts out of the lift', () {
      final theme = AppThemeData.derive(_seed(lift: false));
      expect(
        _lightness(theme.surfaceBase),
        closeTo(_lightness(const Color(0x10101E)), 0.3),
      );
    });

    test('keeps sunken below the seed ground, ignoring the lift', () {
      final lifted = AppThemeData.derive(_seed());
      final unlifted = AppThemeData.derive(_seed(lift: false));
      expect(
        _lightness(lifted.surfaceSunken),
        closeTo(_lightness(unlifted.surfaceSunken), 0.3),
      );
      expect(
        _lightness(lifted.surfaceSunken),
        closeTo(_lightness(const Color(0x10101E)) - 4.1, 0.3),
      );
    });

    test('sets the inspector back at the seed ground, at least a step', () {
      final lifted = AppThemeData.derive(_seed());
      expect(
        _lightness(lifted.surfaceInspector),
        closeTo(_lightness(const Color(0x10101E)), 0.6),
      );
      final unlifted = AppThemeData.derive(_seed(lift: false));
      expect(
        _lightness(unlifted.surfaceBase) -
            _lightness(unlifted.surfaceInspector),
        greaterThanOrEqualTo(3),
      );
    });

    test('puts the card on sunken in light mode', () {
      final theme = AppThemeData.derive(
        _seed(ground: const Color(0xF3F1ED), ink: const Color(0x222222)),
      );
      expect(theme.brightness, Brightness.light);
      expect(theme.surfaceCard, theme.surfaceSunken);
    });

    test('lifts the focused card off the card, toward the ink', () {
      final dark = AppThemeData.derive(_seed());
      expect(
        _lightness(dark.surfaceCardFocus) - _lightness(dark.surfaceCard),
        greaterThanOrEqualTo(3),
      );
      final light = AppThemeData.derive(
        _seed(ground: const Color(0xF3F1ED), ink: const Color(0x222222)),
      );
      expect(
        _lightness(light.surfaceCard) - _lightness(light.surfaceCardFocus),
        greaterThanOrEqualTo(2.5),
      );
    });

    test('mixes the firmer subtle fill further toward the solid', () {
      final theme = AppThemeData.derive(_seed());
      final ground = theme.surfaceBase.oklab;
      final solid = theme.accent.solid.oklab;
      expect(
        theme.accent.subtleStrong.oklab.distanceTo(solid),
        lessThan(theme.accent.subtle.oklab.distanceTo(solid)),
      );
      expect(
        theme.accent.subtleStrong.oklab.distanceTo(ground),
        greaterThan(theme.accent.subtle.oklab.distanceTo(ground)),
      );
    });

    test("dims a pane by its mode's share", () {
      expect(AppThemeData.derive(_seed()).dimAlpha, 89);
      expect(
        AppThemeData.derive(
          _seed(ground: const Color(0xF3F1ED), ink: const Color(0x222222)),
        ).dimAlpha,
        77,
      );
    });

    test('takes the ground hue for selection when the accent clashes', () {
      final near = AppThemeData.derive(_seed(accent: const Color(0x8F70FF)));
      final clashing = AppThemeData.derive(
        _seed(accent: const Color(0x70FF8F)),
      );
      final groundHue = AppThemeData.derive(_seed()).surfaceBase.oklab.hue;
      expect(
        (clashing.surfaceSelected.oklab.hue - groundHue).abs(),
        lessThan(10),
      );
      expect(
        (near.surfaceSelected.oklab.hue - groundHue).abs(),
        greaterThan(5),
      );
    });

    test('takes a named selection role even when it clashes', () {
      final theme = AppThemeData.derive(
        _seed(selectionRole: ThemeRole.success),
      );
      expect(theme.borderFocus, const Color(0x00CC5A));
      expect(
        (theme.surfaceSelected.oklab.hue - const Color(0x00CC5A).oklab.hue)
            .abs(),
        lessThan(10),
      );
    });

    test('keeps the ground hue on ramped steps at temperature 0', () {
      final theme = AppThemeData.derive(_seed(temperature: 0));
      final groundHue = theme.surfaceBase.oklab.hue;
      for (final surface in [theme.surfaceRaised, theme.surfaceCard]) {
        expect((surface.oklab.hue - groundHue).abs(), lessThan(4));
      }
    });

    test('grays surfaces and ink but keeps roles in grayscale', () {
      final theme = AppThemeData.derive(
        _seed(
          ground: const Color(0xF3F1ED),
          ink: const Color(0x2D2620),
          temperature: 0,
          grayscale: true,
        ),
      );
      for (final gray in [
        theme.surfaceBase,
        theme.surfaceInspector,
        theme.surfaceSelected,
        theme.text,
        theme.border,
      ]) {
        expect(gray.oklab.chroma, lessThan(0.004));
      }
      expect(theme.accent.text.oklab.chroma, greaterThan(0.02));
    });

    test('reads every ink rung at its target', () {
      final theme = AppThemeData.derive(_seed());
      expect(theme.text.apcaOn(theme.surfaceBase), closeTo(92, 1.5));
      expect(theme.textMuted.apcaOn(theme.surfaceBase), closeTo(61, 1.5));
    });

    test('carries a faint ink out to the target in its own hue', () {
      const faint = Color(0x8A8AB6);
      final theme = AppThemeData.derive(_seed(ink: faint));
      expect(theme.text.apcaOn(theme.surfaceBase), closeTo(92, 1.5));
      expect((theme.text.oklab.hue - faint.oklab.hue).abs(), lessThan(5));
    });

    test('puts the better reader on each solid', () {
      final theme = AppThemeData.derive(_seed());
      expect(theme.accent.onSolid, const Color(0xFFFFFF));
      expect(theme.info.onSolid, theme.surfaceSunken);
    });

    test('derives every preset to real colors', () {
      for (final theme in appThemes.values) {
        for (final MapEntry(key: token, value: color) in theme.tokens.entries) {
          expect(
            [
              color.red,
              color.green,
              color.blue,
            ].every((channel) => channel >= 0 && channel <= 255),
            isTrue,
            reason: '${theme.name} $token',
          );
        }
      }
    });
  });
}
