import 'dart:math' as math;

import 'package:nocterm/nocterm.dart';

/// APCA lightness contrast.
extension ColorContrast on Color {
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

  static double _apcaLinear(int channel) =>
      math.pow(channel / 255, 2.4).toDouble();
}

const double _apcaBlackThreshold = 0.022;
const double _apcaBlackClamp = 1.414;
const double _apcaMinDelta = 0.0005;
const double _apcaScale = 1.14;
const double _apcaLowClip = 0.1;
const double _apcaLowOffset = 0.027;
