import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// Reports the math theme its context resolves to.
class _Capture extends StatelessComponent {
  const _Capture({required this.onBuild});

  final void Function(MathTheme theme) onBuild;

  @override
  Component build(BuildContext context) {
    onBuild(MathThemeScope.of(context));
    return const SizedBox();
  }
}

const RoleColors _grey = RoleColors(
  text: Color(0x333333),
  subtle: Color(0xEEEEEE),
  border: Color(0x999999),
  solid: Color(0x4D4D4D),
  onSolid: Color(0xFFFFFF),
);

/// An achromatic palette, so the slot colours can only differ by luminance.
const AppThemeData _monochrome = AppThemeData(
  name: 'Monochrome',
  brightness: Brightness.light,
  ambient: AmbientEffect.none,
  surfaceSunken: Color(0xFFFFFF),
  surfaceBase: Color(0xF8F8F8),
  surfaceRaised: Color(0xF0F0F0),
  surfaceOverlay: Color(0xE0E0E0),
  surfaceHover: Color(0xE8E8E8),
  surfaceSelected: Color(0xDDDDDD),
  surfaceChrome: Color(0xE4E4E4),
  surfaceChip: Color(0xDCDCDC),
  borderSubtle: Color(0xCCCCCC),
  border: Color(0xB3B3B3),
  borderStrong: Color(0x999999),
  borderFocus: Color(0x000000),
  text: Color(0x000000),
  textSecondary: Color(0x333333),
  textMuted: Color(0x595959),
  textFaint: Color(0x808080),
  textDisabled: Color(0x999999),
  accent: _grey,
  info: _grey,
  success: _grey,
  warning: _grey,
  danger: _grey,
  special: _grey,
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

  group('MathThemeScope', () {
    test('resolves to none where no scope was installed', () async {
      await testNocterm('no scope', (tester) async {
        MathTheme? captured;
        await tester.pumpComponent(
          _Capture(onBuild: (theme) => captured = theme),
        );
        expect(captured, same(MathTheme.none));
      });
    });

    test('hands its data to descendants', () async {
      await testNocterm('scoped', (tester) async {
        MathTheme? captured;
        await tester.pumpComponent(
          MathThemeScope(
            data: appThemeDefault.math,
            child: _Capture(onBuild: (theme) => captured = theme),
          ),
        );
        expect(captured, appThemeDefault.math);
      });
    });

    test('notifies only when the theme changes', () {
      const child = SizedBox();
      // Two separate derivations of the same app theme: a rebuild that changed
      // nothing must not repaint every equation on screen.
      final before = MathThemeScope(data: appThemeDefault.math, child: child);
      final rederived = MathThemeScope(
        data: appThemeDefault.math,
        child: child,
      );
      const other = MathThemeScope(data: MathTheme.none, child: child);
      expect(rederived.updateShouldNotify(before), isFalse);
      expect(other.updateShouldNotify(before), isTrue);
    });
  });
}
