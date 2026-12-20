import 'package:intentions/intentions.dart';

/// The surfaces a recipe steps out from the chat ground.
enum SurfaceName {
  sunken,
  inspector,
  inspectorWell,
  raised,
  raisedHover,
  card,
  cardFocus,
  hover,
  chrome,
  overlay,
  selected,
  chip,
  chipHover,
}

/// Where a surface's hue comes from.
enum StepHue {
  /// The chat ground's own hue.
  ground,

  /// The selection role's hue, or the ground's when the two clash.
  selection,
}

/// Where a surface sits, in OKLab lightness points (0–100). Positive is
/// brighter.
@model
sealed class SurfaceOffset {
  const SurfaceOffset();
}

/// [points] from the chat ground, after any lift.
@model
final class FromGround extends SurfaceOffset {
  const FromGround(this.points);

  final double points;
}

/// [points] from the seed's ground before it lifted, and at least
/// [atLeast] (when given) below the lifted ground.
@model
final class FromSeedGround extends SurfaceOffset {
  const FromSeedGround(this.points, {this.atLeast});

  final double points;
  final double? atLeast;
}

/// [points] from another surface, nudged further until the two colors
/// actually differ by that much once rounded to 8 bits.
@model
final class FromStep extends SurfaceOffset {
  const FromStep(this.step, this.points);

  final SurfaceName step;
  final double points;
}

/// The very color of another surface.
@model
final class SameAs extends SurfaceOffset {
  const SameAs(this.step);

  final SurfaceName step;
}

/// One surface's place in the ladder.
@model
final class SurfaceStep {
  const SurfaceStep(
    this.offset, {
    this.hue = StepHue.ground,
    this.saturation = 1,
    this.tint = 0,
    this.ramp = true,
  });

  final SurfaceOffset offset;
  final StepHue hue;

  /// The share of the ground's chroma it keeps.
  final double saturation;

  /// Chroma added over that share.
  final double tint;

  /// Whether it takes the temperature lean.
  final bool ramp;
}

/// The lean that brings surfaces to life: steps below the chat push toward
/// [coolHue], steps above it toward [warmHue], further the further they sit
/// from the chat, up to [cap].
@model
final class Temperature {
  const Temperature({
    required this.coolHue,
    required this.warmHue,
    required this.coolPerPoint,
    required this.warmPerPoint,
    required this.cap,
  });

  final double coolHue;
  final double warmHue;
  final double coolPerPoint;
  final double warmPerPoint;
  final double cap;
}

/// The APCA Lc each ink rung reads at on the chat ground.
@model
final class InkRungs {
  const InkRungs({
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.textFaint,
    required this.textDisabled,
    required this.borderSubtle,
    required this.border,
    required this.borderStrong,
  });

  final double text;
  final double textSecondary;
  final double textMuted;
  final double textFaint;
  final double textDisabled;
  final double borderSubtle;
  final double border;
  final double borderStrong;
}

/// How a role's facets come from its solid.
@model
final class RoleRecipe {
  const RoleRecipe({
    required this.textLc,
    required this.textChroma,
    required this.subtleToward,
    required this.subtleStrongToward,
    required this.borderToward,
  });

  /// The APCA Lc role text reads at on the chat ground.
  final double textLc;

  /// Role text's chroma as a share of the solid's.
  final double textChroma;

  /// How far the subtle fill mixes the ground toward the solid.
  final double subtleToward;

  /// How far the firmer subtle fill, for the focused thing, mixes toward it.
  final double subtleStrongToward;

  /// How far the border mixes the ground toward the solid.
  final double borderToward;
}

/// One mode's half of the recipe.
@model
final class ModeRecipe {
  const ModeRecipe({
    required this.groundFloor,
    required this.temperature,
    required this.surfaces,
    required this.ink,
    required this.role,
    required this.dimAlpha,
  });

  /// The dimmest the chat ground may be, in lightness points; dimmer seeds
  /// lift to it, so text can reach its contrast. Null leaves the ground
  /// where the seed put it.
  final double? groundFloor;

  final Temperature temperature;

  /// Every surface, in the order they derive.
  final Map<SurfaceName, SurfaceStep> surfaces;

  final InkRungs ink;
  final RoleRecipe role;

  /// How much of the pane's own ground covers it while another pane has the
  /// keys, out of 255.
  final int dimAlpha;
}

/// How a theme is built from its seed.
@model
final class ThemeRecipe {
  const ThemeRecipe({
    required this.dark,
    required this.light,
    required this.selectionHueClash,
  });

  final ModeRecipe dark;
  final ModeRecipe light;

  /// How far apart, in degrees, the accent's hue and the ground's may be
  /// before selection surfaces take the ground's instead.
  final double selectionHueClash;

  static const ThemeRecipe house = ThemeRecipe(
    selectionHueClash: 30,
    dark: ModeRecipe(
      groundFloor: 21.5,
      temperature: Temperature(
        coolHue: 265,
        warmHue: 75,
        coolPerPoint: 0.004,
        warmPerPoint: 0.0016,
        cap: 0.025,
      ),
      surfaces: {
        SurfaceName.sunken: SurfaceStep(FromSeedGround(-4.1)),
        SurfaceName.inspector: SurfaceStep(
          FromSeedGround(0, atLeast: -3.5),
          saturation: 0.25,
        ),
        SurfaceName.inspectorWell: SurfaceStep(
          FromStep(SurfaceName.inspector, -2.5),
          saturation: 0.25,
        ),
        SurfaceName.raised: SurfaceStep(FromGround(6.5)),
        SurfaceName.raisedHover: SurfaceStep(FromStep(SurfaceName.raised, 3.4)),
        SurfaceName.card: SurfaceStep(FromGround(6)),
        SurfaceName.cardFocus: SurfaceStep(FromStep(SurfaceName.card, 3.4)),
        SurfaceName.hover: SurfaceStep(FromGround(6.4)),
        SurfaceName.chrome: SurfaceStep(
          FromGround(8),
          hue: StepHue.selection,
          tint: 0.019,
          ramp: false,
        ),
        SurfaceName.overlay: SurfaceStep(FromGround(9.4)),
        SurfaceName.selected: SurfaceStep(
          FromGround(13.4),
          hue: StepHue.selection,
          tint: 0.005,
          ramp: false,
        ),
        SurfaceName.chip: SurfaceStep(
          FromGround(17),
          hue: StepHue.selection,
          tint: 0.019,
          ramp: false,
        ),
        SurfaceName.chipHover: SurfaceStep(
          FromStep(SurfaceName.chip, 3.4),
          hue: StepHue.selection,
          tint: 0.019,
          ramp: false,
        ),
      },
      ink: _ink,
      role: RoleRecipe(
        textLc: 80,
        textChroma: 0.8,
        subtleToward: 0.2,
        subtleStrongToward: 0.3,
        borderToward: 0.79,
      ),
      dimAlpha: 89,
    ),
    light: ModeRecipe(
      groundFloor: 93,
      temperature: Temperature(
        coolHue: 265,
        warmHue: 75,
        coolPerPoint: 0,
        warmPerPoint: 0.0016,
        cap: 0.025,
      ),
      surfaces: {
        SurfaceName.sunken: SurfaceStep(FromGround(2.8)),
        SurfaceName.inspector: SurfaceStep(FromGround(-3), saturation: 0.5),
        SurfaceName.inspectorWell: SurfaceStep(
          FromStep(SurfaceName.inspector, -2.8),
          saturation: 0.5,
        ),
        SurfaceName.raised: SurfaceStep(FromGround(-3)),
        SurfaceName.raisedHover: SurfaceStep(
          FromStep(SurfaceName.raised, -2.8),
        ),
        SurfaceName.card: SurfaceStep(SameAs(SurfaceName.sunken)),
        SurfaceName.cardFocus: SurfaceStep(FromStep(SurfaceName.card, -2.8)),
        SurfaceName.hover: SurfaceStep(FromGround(-5.8)),
        SurfaceName.chrome: SurfaceStep(
          FromGround(-5.5),
          hue: StepHue.selection,
          tint: 0.006,
          ramp: false,
        ),
        SurfaceName.overlay: SurfaceStep(FromGround(-8.7)),
        SurfaceName.selected: SurfaceStep(
          FromGround(-12),
          hue: StepHue.selection,
          tint: 0.015,
          ramp: false,
        ),
        SurfaceName.chip: SurfaceStep(
          FromGround(-9.5),
          hue: StepHue.selection,
          ramp: false,
        ),
        SurfaceName.chipHover: SurfaceStep(
          FromStep(SurfaceName.chip, -2.8),
          hue: StepHue.selection,
          ramp: false,
        ),
      },
      ink: _ink,
      role: RoleRecipe(
        textLc: 80,
        textChroma: 0.8,
        subtleToward: 0.12,
        subtleStrongToward: 0.18,
        borderToward: 0.51,
      ),
      dimAlpha: 77,
    ),
  );

  static const InkRungs _ink = InkRungs(
    text: 92,
    textSecondary: 76,
    textMuted: 61,
    textFaint: 46,
    textDisabled: 36,
    borderSubtle: 18,
    border: 28,
    borderStrong: 39,
  );
}
