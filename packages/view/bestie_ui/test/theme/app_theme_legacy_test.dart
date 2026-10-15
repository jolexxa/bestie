import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// One old name and the token it lands on.
class _Mapping {
  _Mapping(this.name, this.legacy, this.token);

  final String name;
  final Color legacy;
  final Color token;
}

/// The mapping table, executable: each old name lands on the token that
/// keeps an unrestyled view looking the way it did.
void main() {
  final theme = appThemeDefault;

  final mappings = [
    _Mapping('background', theme.background, theme.surfaceBase),
    _Mapping('onBackground', theme.onBackground, theme.text),
    _Mapping('surface', theme.surface, theme.surfaceRaised),
    _Mapping('onSurface', theme.onSurface, theme.text),
    _Mapping('surfaceAccent', theme.surfaceAccent, theme.surfaceSelected),
    _Mapping(
      'tabBarBackground',
      theme.tabBarBackground,
      theme.surfaceChrome,
    ),
    _Mapping(
      'tabUnselectedBackground',
      theme.tabUnselectedBackground,
      theme.surfaceChip,
    ),
    _Mapping('tabSelectedBorder', theme.tabSelectedBorder, theme.border),
    _Mapping(
      'tabUnselectedBorder',
      theme.tabUnselectedBorder,
      theme.accent.border,
    ),
    _Mapping('hover', theme.hover, theme.surfaceHover),
    _Mapping('errorHover', theme.errorHover, theme.danger.subtle),
    _Mapping('primaryTint', theme.primaryTint, theme.accent.subtle),
    _Mapping(
      'primaryTintSelected',
      theme.primaryTintSelected,
      theme.surfaceSelected,
    ),
    _Mapping('outline', theme.outline, theme.borderSubtle),
    _Mapping('outlineVariant', theme.outlineVariant, theme.border),
    _Mapping('scrollGrip', theme.scrollGrip, theme.scrollbarGrip),
    _Mapping('muted', theme.muted, theme.textMuted),
    _Mapping('mutedAccent', theme.mutedAccent, theme.textFaint),
    _Mapping('onMuted', theme.onMuted, theme.surfaceBase),
    _Mapping('highVisibility', theme.highVisibility, theme.special.text),
    _Mapping('loading', theme.loading, theme.accent.text),
    _Mapping('primary', theme.primary, theme.accent.text),
    _Mapping('onPrimary', theme.onPrimary, theme.surfaceBase),
    _Mapping('secondary', theme.secondary, theme.info.text),
    _Mapping('onSecondary', theme.onSecondary, theme.surfaceBase),
    _Mapping('onInfo', theme.onInfo, theme.surfaceBase),
    _Mapping('infoAccent', theme.infoAccent, theme.info.border),
    _Mapping('error', theme.error, theme.danger.text),
    _Mapping('onError', theme.onError, theme.surfaceBase),
    _Mapping('errorAccent', theme.errorAccent, theme.danger.border),
    _Mapping('onSuccess', theme.onSuccess, theme.surfaceBase),
    _Mapping('successAccent', theme.successAccent, theme.success.border),
    _Mapping('onWarning', theme.onWarning, theme.surfaceBase),
    _Mapping('selection', theme.selection, theme.surfaceSelected),
    _Mapping('onSelection', theme.onSelection, theme.text),
  ];

  for (final mapping in mappings) {
    test('${mapping.name} maps onto its token', () {
      expect(mapping.legacy, mapping.token);
    });
  }
}
