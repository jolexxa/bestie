import 'dart:math' as math;

import 'package:nocterm/nocterm.dart';

/// WCAG 2 relative luminance and contrast ratios, and APCA lightness
/// contrast.
extension ColorContrast on Color {
  double get relativeLuminance =>
      0.2126 * _linear(red) + 0.7152 * _linear(green) + 0.0722 * _linear(blue);

  /// The contrast ratio between this color and [other], from 1 to 21.
  double contrastWith(Color other) {
    final a = relativeLuminance;
    final b = other.relativeLuminance;
    return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
  }

  /// APCA (version 0.1.9) lightness contrast of this color as text on
  /// [background], as an unsigned Lc from 0 to about 106. Body text wants 90,
  /// secondary text 75, and anything below 45 is decoration.
  double apcaOn(Color background) {
    final textY = _apcaLuminance;
    final backgroundY = background._apcaLuminance;
    if ((backgroundY - textY).abs() < _apcaMinDelta) return 0;
    final darkText = backgroundY > textY;
    final contrast = darkText
        ? (math.pow(backgroundY, 0.56) - math.pow(textY, 0.57)) * _apcaScale
        : (math.pow(backgroundY, 0.65) - math.pow(textY, 0.62)) * _apcaScale;
    if (contrast.abs() < _apcaLowClip) return 0;
    return (contrast.abs() - _apcaLowOffset) * 100;
  }

  double get _apcaLuminance {
    final y =
        0.2126729 * _apcaLinear(red) +
        0.7151522 * _apcaLinear(green) +
        0.072175 * _apcaLinear(blue);
    return y > _apcaBlackThreshold
        ? y
        : y + math.pow(_apcaBlackThreshold - y, _apcaBlackClamp);
  }

  static double _linear(int channel) {
    final fraction = channel / 255;
    return fraction <= 0.03928
        ? fraction / 12.92
        : math.pow((fraction + 0.055) / 1.055, 2.4).toDouble();
  }

  static double _apcaLinear(int channel) =>
      math.pow(channel / 255, 2.4).toDouble();
}

const double _apcaBlackThreshold = 0.022;
const double _apcaBlackClamp = 1.414;
const double _apcaMinDelta = 0.0005;
const double _apcaScale = 1.14;
const double _apcaLowClip = 0.1;
const double _apcaLowOffset = 0.027;
