import 'dart:math' as math;

import 'package:best_text/best_text.dart' show EditorTheme;
import 'package:bestie_ui/src/theme/ambient_effect.dart';
import 'package:bestie_ui/src/theme/contrast.dart';
import 'package:bestie_ui/src/theme/oklab.dart';
import 'package:bestie_ui/src/theme/role_colors.dart';
import 'package:bestie_ui/src/theme/theme_recipe.dart';
import 'package:bestie_ui/src/theme/theme_seed.dart';
import 'package:intentions/intentions.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';

part 'app_theme_derive.dart';
part 'app_theme_math.dart';
part 'app_theme_syntax.dart';
part 'app_theme_type.dart';

/// How much of the page shows through the scrim behind an overlay.
const int _scrimAlpha = 140;

/// The semantic palette for the entire app, and the styling it derives for
/// nocterm, prose, code and math. Each derived theme is built once per
/// instance, so everything below a theme shares one until the theme changes.
@model
class AppThemeData {
  AppThemeData({
    required this.name,
    required this.brightness,
    required this.ambient,
    required this.surfaceSunken,
    required this.surfaceBase,
    required this.surfaceRaised,
    required this.surfaceOverlay,
    required this.surfaceHover,
    required this.surfaceSelected,
    required this.surfaceChrome,
    required this.surfaceChip,
    required this.surfaceChipHover,
    required this.surfaceRaisedHover,
    required this.surfaceInspector,
    required this.surfaceInspectorWell,
    required this.surfaceCard,
    required this.surfaceCardFocus,
    required this.borderSubtle,
    required this.border,
    required this.borderStrong,
    required this.borderFocus,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.textFaint,
    required this.textDisabled,
    required this.accent,
    required this.info,
    required this.success,
    required this.warning,
    required this.danger,
    required this.special,
    required this.dimAlpha,
  });

  /// The theme [recipe] builds from [seed].
  factory AppThemeData.derive(
    ThemeSeed seed, {
    ThemeRecipe recipe = ThemeRecipe.house,
  }) {
    final derived = _Derivation(seed, recipe);
    final surfaces = derived.surfaces;
    final rungs = derived.mode.ink;
    return AppThemeData(
      name: seed.name,
      brightness: derived.brightness,
      ambient: seed.ambient,
      surfaceSunken: surfaces[SurfaceName.sunken]!,
      surfaceBase: derived.ground,
      surfaceRaised: surfaces[SurfaceName.raised]!,
      surfaceOverlay: surfaces[SurfaceName.overlay]!,
      surfaceHover: surfaces[SurfaceName.hover]!,
      surfaceSelected: surfaces[SurfaceName.selected]!,
      surfaceChrome: surfaces[SurfaceName.chrome]!,
      surfaceChip: surfaces[SurfaceName.chip]!,
      surfaceChipHover: surfaces[SurfaceName.chipHover]!,
      surfaceRaisedHover: surfaces[SurfaceName.raisedHover]!,
      surfaceInspector: surfaces[SurfaceName.inspector]!,
      surfaceInspectorWell: surfaces[SurfaceName.inspectorWell]!,
      surfaceCard: surfaces[SurfaceName.card]!,
      surfaceCardFocus: surfaces[SurfaceName.cardFocus]!,
      borderSubtle: derived.inkRung(rungs.borderSubtle),
      border: derived.inkRung(rungs.border),
      borderStrong: derived.inkRung(rungs.borderStrong),
      borderFocus: seed.solidOf(seed.selectionRole),
      text: derived.inkRung(rungs.text),
      textSecondary: derived.inkRung(rungs.textSecondary),
      textMuted: derived.inkRung(rungs.textMuted),
      textFaint: derived.inkRung(rungs.textFaint),
      textDisabled: derived.inkRung(rungs.textDisabled),
      accent: derived.role(seed.accent),
      info: derived.role(seed.info),
      success: derived.role(seed.success),
      warning: derived.role(seed.warning),
      danger: derived.role(seed.danger),
      special: derived.role(seed.special),
      dimAlpha: derived.mode.dimAlpha,
    );
  }

  /// The display name, and the key a config file stores.
  final String name;

  final Brightness brightness;

  /// The decorative motion this theme plays.
  final AmbientEffect ambient;

  /// Wells, shells and the selected message.
  final Color surfaceSunken;

  /// The page: chat and the top bar.
  final Color surfaceBase;

  /// Trays lifted off the page.
  final Color surfaceRaised;

  /// Neutral cards and the progress track.
  final Color surfaceOverlay;

  /// The row under the mouse.
  final Color surfaceHover;

  /// The selected one-line row.
  final Color surfaceSelected;

  /// The status bar.
  final Color surfaceChrome;

  /// An inactive tab chip.
  final Color surfaceChip;

  /// A chip under the mouse.
  final Color surfaceChipHover;

  /// A tray row under the mouse.
  final Color surfaceRaisedHover;

  /// The inspector pane, a step back from the chat.
  final Color surfaceInspector;

  /// Wells inside the inspector.
  final Color surfaceInspectorWell;

  /// The inspector's summary card, the one lit thing in the pane.
  final Color surfaceCard;

  /// The card while its pane has the keys.
  final Color surfaceCardFocus;

  final Color borderSubtle;
  final Color border;
  final Color borderStrong;

  /// The selection bar and the focused edge.
  final Color borderFocus;

  /// Body text.
  final Color text;

  final Color textSecondary;
  final Color textMuted;
  final Color textFaint;
  final Color textDisabled;

  /// Bestie, and the active thing.
  final RoleColors accent;

  /// Live: running, streaming, loading.
  final RoleColors info;

  /// Finished well, or added.
  final RoleColors success;

  /// Needs attention but did not fail.
  final RoleColors warning;

  /// Failed, removed or destructive.
  final RoleColors danger;

  /// The model's own thinking.
  final RoleColors special;

  /// How much of a pane's own ground covers it while another pane has the
  /// keys, out of 255.
  final int dimAlpha;

  /// The colors [role] wears in this theme.
  RoleColors roleOf(ThemeRole role) => switch (role) {
    ThemeRole.accent => accent,
    ThemeRole.info => info,
    ThemeRole.success => success,
    ThemeRole.warning => warning,
    ThemeRole.danger => danger,
    ThemeRole.special => special,
  };

  Color get chatUser => info.text;
  Color get chatAssistant => accent.text;
  Color get chatTool => textMuted;
  Color get chatSystem => textMuted;
  Color get chatReasoning => special.text;

  Color get diffAddedLine => success.subtle;
  Color get diffAddedWord => success.border;
  Color get diffAddedSign => success.text;
  Color get diffRemovedLine => danger.subtle;
  Color get diffRemovedWord => danger.border;
  Color get diffRemovedSign => danger.text;
  Color get diffGutter => textFaint;

  Color get progressIndicator => info.solid;
  Color get progressTrack => surfaceOverlay;
  Color get scrollbarTrack => borderSubtle;
  Color get scrollbarGrip => border;

  /// Text that stays readable through the scrim.
  Color get scrimText => borderSubtle;

  /// The page at partial alpha, for dimming behind an overlay.
  Color get scrim => surfaceBase.withAlpha(_scrimAlpha);

  /// The chat's ground at partial alpha, over the chat while the workspace
  /// has the keys.
  Color get chatDim => surfaceBase.withAlpha(dimAlpha);

  /// The inspector's ground at partial alpha, over the workspace while the
  /// chat has the keys.
  Color get workspaceDim => surfaceInspector.withAlpha(dimAlpha);

  Color get cursorBackground => text;
  Color get cursorText => surfaceBase;

  Color get codeKeyword => special.text;
  Color get codeType => info.text;
  Color get codeNumber => warning.text;

  /// Markdown in body ink with the headings on the scale and bold in the
  /// accent.
  late final MarkdownTheme markdown = _markdownFor(this);

  /// Syntax colours drawn from the palette, with code blocks on the raised
  /// surface.
  late final HighlightTheme syntax = _syntaxFor(this);

  /// The editor painting [syntax] scopes.
  late final EditorTheme editor = EditorTheme(highlight: syntax.styles);

  /// Math coloured by identifier, four slots from the palette.
  late final MathTheme math = _mathFor(this);

  /// The theme nocterm's own widgets draw with. Its primary is the text
  /// cursor, the one thing nocterm uses it for.
  late final TuiThemeData tui = TuiThemeData(
    brightness: brightness,
    background: surfaceBase,
    onBackground: text,
    surface: surfaceRaised,
    onSurface: text,
    primary: cursorBackground,
    onPrimary: cursorText,
    secondary: info.solid,
    onSecondary: info.onSolid,
    error: danger.solid,
    onError: danger.onSolid,
    success: success.solid,
    onSuccess: success.onSolid,
    warning: warning.solid,
    onWarning: warning.onSolid,
    outline: borderSubtle,
    outlineVariant: border,
    selection: surfaceSelected,
    onSelection: text,
  );
}

@model
class AppTheme extends InheritedComponent {
  const AppTheme({
    required this.data,
    required super.child,
    super.key,
  });

  final AppThemeData data;

  static AppThemeData of(BuildContext context) {
    final theme = context.dependOnInheritedComponentOfExactType<AppTheme>();
    return theme!.data;
  }

  @override
  bool updateShouldNotify(AppTheme oldComponent) {
    return !identical(data, oldComponent.data);
  }
}
