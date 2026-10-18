import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('Oklab', () {
    test('puts black at 0 and white at 1 with no chroma', () {
      final black = const Color.fromRGB(0, 0, 0).oklab;
      final white = const Color.fromRGB(255, 255, 255).oklab;

      expect(black.l, closeTo(0, 1e-6));
      expect(white.l, closeTo(1, 1e-4));
      expect(white.chroma, closeTo(0, 1e-4));
    });

    test('round-trips every channel of an sRGB color', () {
      for (final color in const [
        Color.fromRGB(255, 0, 0),
        Color.fromRGB(0, 255, 0),
        Color.fromRGB(0, 0, 255),
        Color.fromRGB(28, 31, 46),
        Color.fromRGB(240, 226, 199),
      ]) {
        expect(color.oklab.color, color);
      }
    });

    test('reads the hue as an angle from 0 up to 360', () {
      expect(const Oklab(0.5, 0.1, 0).hue, closeTo(0, 1e-9));
      expect(const Oklab(0.5, 0, 0.1).hue, closeTo(90, 1e-9));
      expect(const Oklab(0.5, 0, -0.1).hue, closeTo(270, 1e-9));
    });

    test('mixes from itself at 0 to the other color at 1', () {
      const from = Oklab(0.2, 0.05, -0.02);
      const to = Oklab(0.8, -0.04, 0.1);

      expect(from.mix(to, 0).distanceTo(from), 0);
      expect(from.mix(to, 1).distanceTo(to), closeTo(0, 1e-12));
      expect(
        from.mix(to, 0.5).distanceTo(const Oklab(0.5, 0.005, 0.04)),
        closeTo(0, 1e-12),
      );
    });

    test('pushes toward a hue without touching lightness', () {
      final pushed = const Oklab(0.6, 0, 0).pushedToward(90, 0.03);

      expect(pushed.l, 0.6);
      expect(pushed.a, closeTo(0, 1e-12));
      expect(pushed.b, closeTo(0.03, 1e-12));
    });

    test('measures the straight-line distance between colors', () {
      expect(const Oklab(0, 0, 0).distanceTo(const Oklab(0, 0.03, 0.04)), 0.05);
    });

    test('brings an out-of-gamut color in by chroma, keeping its hue', () {
      const vivid = Oklch(0.7, 0.4, 150);
      final fitted = vivid.color.oklab;

      expect(fitted.chroma, lessThan(vivid.chroma));
      expect(fitted.l, closeTo(0.7, 0.01));
      expect(fitted.hue, closeTo(150, 2));
    });

    test('clamps lightness past either end', () {
      expect(const Oklab(1.5, 0, 0).color, const Color.fromRGB(255, 255, 255));
      expect(const Oklab(-0.5, 0, 0).color, const Color.fromRGB(0, 0, 0));
    });
  });

  group('Oklch', () {
    test('is the polar form of the same color', () {
      final lab = const Oklch(0.5, 0.1, 90).oklab;

      expect(lab.l, 0.5);
      expect(lab.a, closeTo(0, 1e-12));
      expect(lab.b, closeTo(0.1, 1e-12));
      expect(const Oklch(0.5, 0.1, 90).color, lab.color);
    });
  });
}
