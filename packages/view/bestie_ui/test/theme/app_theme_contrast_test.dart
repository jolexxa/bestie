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

      test('body text reads on the card and in the inspector', () {
        for (final ground in [theme.surfaceCard, theme.surfaceInspector]) {
          expect(theme.text.apcaOn(ground), greaterThanOrEqualTo(85));
          for (final role in theme.roles) {
            expect(role.text.apcaOn(ground), greaterThanOrEqualTo(60));
          }
        }
      });

      test('text still reads through a dimmed pane', () {
        expect(
          Color.alphaBlend(theme.chatDim, theme.text).apcaOn(theme.surfaceBase),
          greaterThanOrEqualTo(46),
        );
        expect(
          Color.alphaBlend(
            theme.workspaceDim,
            theme.text,
          ).apcaOn(theme.surfaceInspector),
          greaterThanOrEqualTo(46),
        );
      });

      test('role text reads on its own subtle fills', () {
        for (final role in [theme.accent, theme.info]) {
          expect(role.text.apcaOn(role.subtle), greaterThanOrEqualTo(60));
          expect(role.text.apcaOn(role.subtleStrong), greaterThanOrEqualTo(60));
        }
      });

      test('surfaces that touch stay told apart', () {
        for (final pair in theme.touchingSurfaces) {
          final lightness = (pair.top.oklab.l - pair.under.oklab.l).abs() * 100;
          final distance = pair.top.oklab.distanceTo(pair.under.oklab);
          expect(
            lightness >= 2 || distance >= 0.03,
            isTrue,
            reason: '${pair.where}: ${lightness.toStringAsFixed(1)} L apart',
          );
        }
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

  List<_Touching> get touchingSurfaces => [
    _Touching(surfaceHover, surfaceBase, 'a hovered chat row'),
    _Touching(surfaceSunken, surfaceBase, 'a selected multi-line message'),
    _Touching(surfaceSelected, surfaceBase, 'a selected row'),
    _Touching(surfaceSelected, surfaceHover, 'selected beside hovered'),
    _Touching(surfaceRaised, surfaceBase, 'a tray beside the chat'),
    _Touching(surfaceRaisedHover, surfaceRaised, 'a hovered tray row'),
    _Touching(surfaceSelected, surfaceRaised, 'a selection in a tray'),
    _Touching(
      surfaceSelected,
      surfaceRaisedHover,
      'selected beside hovered in a tray',
    ),
    _Touching(surfaceInspector, surfaceBase, 'the inspector beside the chat'),
    _Touching(surfaceCard, surfaceInspector, 'the card in the inspector'),
    _Touching(surfaceCardFocus, surfaceCard, 'the focused card'),
    for (final MapEntry(key: name, value: role) in {
      'accent': accent,
      'info': info,
    }.entries) ...[
      _Touching(role.subtle, surfaceInspector, 'a $name header at rest'),
      _Touching(role.subtleStrong, surfaceInspector, 'a focused $name header'),
      _Touching(role.subtleStrong, role.subtle, 'a $name header taking focus'),
    ],
    _Touching(
      surfaceInspectorWell,
      surfaceInspector,
      'a well in the inspector',
    ),
    _Touching(surfaceChip, surfaceBase, 'a chip on the chat'),
    _Touching(surfaceChip, surfaceChrome, 'a chip on chrome'),
    _Touching(surfaceChipHover, surfaceChip, 'a hovered chip'),
    _Touching(surfaceChrome, surfaceBase, 'the status bar'),
    _Touching(surfaceOverlay, surfaceBase, 'a banner'),
  ];
}

/// Two surfaces that meet on screen.
class _Touching {
  const _Touching(this.top, this.under, this.where);

  final Color top;
  final Color under;
  final String where;
}
