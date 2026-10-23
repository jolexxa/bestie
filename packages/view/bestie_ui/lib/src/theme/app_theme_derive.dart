part of 'app_theme.dart';

/// Builds a theme from [seed] by a recipe, once.
class _Derivation {
  _Derivation(this.seed, ThemeRecipe recipe) {
    final seedGround = seed.ground.oklab;
    brightness = seedGround.l > _midLightness
        ? Brightness.light
        : Brightness.dark;
    mode = brightness == Brightness.light ? recipe.light : recipe.dark;
    final floor = mode.groundFloor;
    lift = seed.lift && floor != null
        ? math.max(0, floor / 100 - seedGround.l)
        : 0;
    groundChroma = seed.grayscale ? 0 : seedGround.chroma;
    groundHue = seedGround.hue;
    groundLightness = seedGround.l + lift;
    ground = Oklch(groundLightness, groundChroma, groundHue).color;
    final selectionRoleHue = seed.solidOf(seed.selectionRole).oklab.hue;
    selectionHue =
        seed.selectionRole != ThemeRole.accent ||
            _hueDistance(selectionRoleHue, groundHue) <=
                recipe.selectionHueClash
        ? selectionRoleHue
        : groundHue;
    _deriveSurfaces();
  }

  final ThemeSeed seed;
  late final Brightness brightness;
  late final ModeRecipe mode;
  late final double lift;
  late final double groundChroma;
  late final double groundHue;
  late final double groundLightness;
  late final Color ground;
  late final double selectionHue;
  final Map<SurfaceName, Color> surfaces = {};
  final Map<SurfaceName, double> _offsets = {};

  void _deriveSurfaces() {
    for (final MapEntry(key: name, value: step) in mode.surfaces.entries) {
      switch (step.offset) {
        case SameAs(step: final other):
          surfaces[name] = surfaces[other]!;
          _offsets[name] = _offsets[other]!;
        case FromGround(:final points):
          _place(name, step, points);
        case FromSeedGround(:final points, :final atLeast):
          final offset = points - lift * 100;
          _place(
            name,
            step,
            atLeast == null ? offset : math.min(offset, atLeast),
          );
        case FromStep(step: final parent, :final points):
          _placeFrom(name, step, parent, points);
      }
    }
  }

  void _place(SurfaceName name, SurfaceStep step, double offset) {
    _offsets[name] = offset;
    surfaces[name] = _surface(step, offset);
  }

  void _placeFrom(
    SurfaceName name,
    SurfaceStep step,
    SurfaceName parent,
    double points,
  ) {
    final parentLightness = surfaces[parent]!.oklab.l;
    var offset = _offsets[parent]! + points;
    var color = _surface(step, offset);
    for (
      var nudge = 0;
      nudge < _maxNudges &&
          (color.oklab.l - parentLightness).abs() * 100 <
              points.abs() * _nudgeShare;
      nudge++
    ) {
      offset += points.sign * _nudgePoints;
      color = _surface(step, offset);
    }
    _offsets[name] = offset;
    surfaces[name] = color;
  }

  Color _surface(SurfaceStep step, double offset) {
    final lightness = groundLightness + offset / 100;
    final chroma = seed.grayscale
        ? 0.0
        : groundChroma * step.saturation + step.tint;
    final hue = switch (step.hue) {
      StepHue.ground => groundHue,
      StepHue.selection => selectionHue,
    };
    final base = Oklch(lightness, chroma, hue).color;
    if (!step.ramp || seed.temperature == 0 || offset == 0) return base;
    final temperature = mode.temperature;
    final cool = offset < 0;
    final perPoint = cool ? temperature.coolPerPoint : temperature.warmPerPoint;
    final amount =
        seed.temperature * math.min(perPoint * offset.abs(), temperature.cap);
    final towardHue = cool
        ? seed.shadowHue ?? temperature.coolHue
        : seed.highlightHue ?? temperature.warmHue;
    return base.oklab.pushedToward(towardHue, amount).color;
  }

  Color get ink =>
      seed.grayscale ? Oklch(seed.ink.oklab.l, 0, 0).color : seed.ink;

  /// The ground mixed toward [ink] until it reads at [lc] on the ground; an
  /// ink too faint to get there darkens or lightens in its own hue instead.
  Color inkRung(double lc) {
    final inkColor = ink;
    final inkLab = inkColor.oklab;
    if (inkColor.apcaOn(ground) <= lc) {
      return _readingAt(lc, inkLab.chroma, inkLab.hue);
    }
    final from = ground.oklab;
    final to = inkLab;
    var low = 0.0;
    var high = 1.0;
    for (var step = 0; step < _bisections; step++) {
      final middle = (low + high) / 2;
      from.mix(to, middle).color.apcaOn(ground) < lc
          ? low = middle
          : high = middle;
    }
    return from.mix(to, high).color;
  }

  RoleColors role(Color solid) {
    final recipe = mode.role;
    final solidLab = solid.oklab;
    final groundLab = ground.oklab;
    final sunken = surfaces[SurfaceName.sunken]!;
    return RoleColors(
      text: _roleText(solidLab, recipe),
      subtle: groundLab.mix(solidLab, recipe.subtleToward).color,
      subtleStrong: groundLab.mix(solidLab, recipe.subtleStrongToward).color,
      border: groundLab.mix(solidLab, recipe.borderToward).color,
      solid: solid,
      onSolid: _white.apcaOn(solid) > sunken.apcaOn(solid) ? _white : sunken,
    );
  }

  Color _roleText(Oklab solid, RoleRecipe recipe) =>
      _readingAt(recipe.textLc, solid.chroma * recipe.textChroma, solid.hue);

  /// The color of [chroma] and [hue] that reads at [lc] on the ground, away
  /// from it in lightness.
  Color _readingAt(double lc, double chroma, double hue) {
    var low = ground.oklab.l;
    var high = brightness == Brightness.dark ? 1.0 : 0.0;
    for (var step = 0; step < _bisections; step++) {
      final middle = (low + high) / 2;
      Oklch(middle, chroma, hue).color.apcaOn(ground) < lc
          ? low = middle
          : high = middle;
    }
    return Oklch(high, chroma, hue).color;
  }

  static double _hueDistance(double first, double second) =>
      ((first - second + 540) % 360 - 180).abs();

  static const double _midLightness = 0.5;
  static const int _bisections = 40;
  static const int _maxNudges = 8;
  static const double _nudgePoints = 0.5;
  static const double _nudgeShare = 0.95;
  static const Color _white = Color(0xFFFFFF);
}
