import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

void main() {
  group('AppThemeShim', () {
    test('every theme feeds nocterm a theme', () {
      for (final theme in appThemes.values) {
        expect(theme.tui, isNotNull, reason: theme.name);
      }
    });

    test('the gimmick themes carry their effect', () {
      expect(santa.ambient, AmbientEffect.snow);
      expect(neo.ambient, AmbientEffect.matrixRain);
      expect(pasture.ambient, AmbientEffect.wind);
    });

    test('every other theme is still', () {
      final still = appThemes.values.where(
        (theme) => theme != santa && theme != neo && theme != pasture,
      );
      for (final theme in still) {
        expect(theme.ambient, AmbientEffect.none, reason: theme.name);
      }
    });
  });
}
