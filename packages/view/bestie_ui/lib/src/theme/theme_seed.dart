import 'package:bestie_ui/src/theme/ambient_effect.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// The six roles a theme colors.
enum ThemeRole { accent, info, success, warning, danger, special }

/// What a theme is: its chat ground, its ink, a solid per role, and the
/// dials that give it personality. The recipe derives everything else.
@model
final class ThemeSeed {
  const ThemeSeed({
    required this.name,
    required this.ground,
    required this.ink,
    required this.accent,
    required this.info,
    required this.success,
    required this.warning,
    required this.danger,
    required this.special,
    this.ambient = AmbientEffect.none,
    this.temperature = 1,
    this.selectionRole = ThemeRole.accent,
    this.lift = true,
    this.shadowHue,
    this.highlightHue,
    this.grayscale = false,
  });

  /// The display name, and the key a config file stores.
  final String name;

  /// The chat's background.
  final Color ground;

  /// The brightest text; every ink rung mixes the ground toward it.
  final Color ink;

  final Color accent;
  final Color info;
  final Color success;
  final Color warning;
  final Color danger;
  final Color special;

  /// The decorative motion this theme plays.
  final AmbientEffect ambient;

  /// How hard the steps around the chat lean cool below it and warm above
  /// it: 0 keeps the theme's hues, 1 is the house lean.
  final double temperature;

  /// The role whose hue selection surfaces and the focus edge take.
  final ThemeRole selectionRole;

  /// Whether a dark ground rises to the recipe's floor.
  final bool lift;

  /// The hue steps below the chat lean toward, in place of the recipe's cool.
  final double? shadowHue;

  /// The hue steps above the chat lean toward, in place of the recipe's warm.
  final double? highlightHue;

  /// Whether surfaces and ink carry no hue; roles keep theirs.
  final bool grayscale;

  Color solidOf(ThemeRole role) => switch (role) {
    ThemeRole.accent => accent,
    ThemeRole.info => info,
    ThemeRole.success => success,
    ThemeRole.warning => warning,
    ThemeRole.danger => danger,
    ThemeRole.special => special,
  };
}
