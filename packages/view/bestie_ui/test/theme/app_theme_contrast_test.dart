import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// The presets are authored by hand to these floors; a mistyped value shows
/// up here before it shows up on screen.
void main() {
  for (final theme in appThemes.values) {
    group(theme.name, () {
      double onPage(Color color) => color.apcaOn(theme.surfaceBase);

      test('text brightnesses step down in order and body text reads', () {
        final brightnesses = [
          theme.text,
          theme.textSecondary,
          theme.textMuted,
          theme.textFaint,
          theme.textDisabled,
        ].map(onPage).toList();
        expect(brightnesses.first, greaterThanOrEqualTo(85));
        for (var step = 1; step < brightnesses.length; step++) {
          expect(
            brightnesses[step],
            lessThan(brightnesses[step - 1]),
            reason: 'step $step',
          );
        }
      });

      test('every role reads as text and on its own solid', () {
        for (final role in theme.roles) {
          expect(onPage(role.text), greaterThanOrEqualTo(70));
          expect(role.onSolid.apcaOn(role.solid), greaterThanOrEqualTo(60));
        }
      });

      test('the three pane surfaces are told apart', () {
        expect(
          {theme.surfaceSunken, theme.surfaceBase, theme.surfaceRaised},
          hasLength(3),
        );
      });
    });
  }

  test('eighteen themes, eight of them light', () {
    expect(appThemes, hasLength(18));
    expect(
      appThemes.values.where((t) => t.brightness == Brightness.light),
      hasLength(8),
    );
    expect(appThemeDefault, same(jellyBean));
  });
}

extension on AppThemeData {
  List<RoleColors> get roles => [
    accent,
    info,
    success,
    warning,
    danger,
    special,
  ];
}
