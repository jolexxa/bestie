import 'dart:math' as math;

import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// A color in OKLab: perceptual lightness [l] from 0 to 1, and the
/// green–red [a] and blue–yellow [b] axes.
@model
final class Oklab {
  const Oklab(this.l, this.a, this.b);

  final double l;
  final double a;
  final double b;

  /// How colorful it is; 0 is gray.
  double get chroma => math.sqrt(a * a + b * b);

  /// The hue angle in degrees, from 0 up to 360.
  double get hue => (math.atan2(b, a) * 180 / math.pi + 360) % 360;

  /// The color [fraction] of the way from this one to [other].
  Oklab mix(Oklab other, double fraction) => Oklab(
    l + (other.l - l) * fraction,
    a + (other.a - a) * fraction,
    b + (other.b - b) * fraction,
  );

  /// This color nudged [amount] toward [hue] (in degrees), lightness kept.
  Oklab pushedToward(double hue, double amount) {
    final radians = hue * math.pi / 180;
    return Oklab(
      l,
      a + amount * math.cos(radians),
      b + amount * math.sin(radians),
    );
  }

  /// Euclidean distance; about 0.02 is the smallest difference people notice.
  double distanceTo(Oklab other) => math.sqrt(
    math.pow(l - other.l, 2) +
        math.pow(a - other.a, 2) +
        math.pow(b - other.b, 2),
  );

  /// The nearest sRGB color with this lightness and hue: chroma comes down
  /// until every channel fits.
  Color get color {
    final lightness = l.clamp(0.0, 1.0);
    final full = _encoded(lightness, a, b);
    if (_inGamut(full)) return _quantized(full);
    var kept = 0.0;
    var dropped = 1.0;
    for (var step = 0; step < _gamutSteps; step++) {
      final middle = (kept + dropped) / 2;
      _inGamut(_encoded(lightness, a * middle, b * middle))
          ? kept = middle
          : dropped = middle;
    }
    return _quantized(_encoded(lightness, a * kept, b * kept));
  }

  static List<double> _encoded(double l, double a, double b) {
    final long = math
        .pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        .toDouble();
    final medium = math
        .pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        .toDouble();
    final short = math
        .pow(l - 0.0894841775 * a - 1.291485548 * b, 3)
        .toDouble();
    return [
      4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
      -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
      -0.0041960863 * long - 0.7034186147 * medium + 1.707614701 * short,
    ].map(_gammaEncoded).toList();
  }

  static bool _inGamut(List<double> channels) => channels.every(
    (channel) => channel >= -_gamutSlack && channel <= 1 + _gamutSlack,
  );

  static Color _quantized(List<double> channels) {
    final [red, green, blue] = [
      for (final channel in channels) (channel.clamp(0.0, 1.0) * 255).round(),
    ];
    return Color.fromRGB(red, green, blue);
  }

  static double _gammaEncoded(double linear) => linear <= 0.0031308
      ? 12.92 * linear
      : 1.055 * math.pow(linear, 1 / 2.4) - 0.055;

  static const int _gamutSteps = 30;
  static const double _gamutSlack = 0.0005;
}

/// A color in OKLab's polar form: [lightness], [chroma] and [hue] in degrees.
@model
final class Oklch {
  const Oklch(this.lightness, this.chroma, this.hue);

  final double lightness;
  final double chroma;
  final double hue;

  Oklab get oklab {
    final radians = hue * math.pi / 180;
    return Oklab(
      lightness,
      chroma * math.cos(radians),
      chroma * math.sin(radians),
    );
  }

  Color get color => oklab.color;
}

/// A color's place in OKLab.
extension ColorOklab on Color {
  Oklab get oklab {
    final [red, green, blue] = [
      for (final channel in [this.red, this.green, this.blue])
        _linear(channel / 255),
    ];
    final long = _cubeRoot(
      0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue,
    );
    final medium = _cubeRoot(
      0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue,
    );
    final short = _cubeRoot(
      0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue,
    );
    return Oklab(
      0.2104542553 * long + 0.793617785 * medium - 0.0040720453 * short,
      1.9779984951 * long - 2.428592205 * medium + 0.4505937099 * short,
      0.0259040371 * long + 0.7827717662 * medium - 0.808675766 * short,
    );
  }

  static double _linear(double encoded) => encoded <= 0.04045
      ? encoded / 12.92
      : math.pow((encoded + 0.055) / 1.055, 2.4).toDouble();

  static double _cubeRoot(double value) => math.pow(value, 1 / 3).toDouble();
}
