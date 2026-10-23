import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _high = Color(0x00FF00);
const _mid = Color(0xFFFF00);
const _low = Color(0xFF8000);
const _critical = Color(0xFF0000);

Color _at(int percent) => ColorPercent.forPercent(
  percent: percent,
  high: _high,
  mid: _mid,
  low: _low,
  critical: _critical,
);

void main() {
  group('ColorPercent.forPercent', () {
    test('lands on each stop exactly', () {
      expect(_at(100), _high);
      expect(_at(50), _mid);
      expect(_at(25), _low);
      expect(_at(0), _critical);
    });

    test('blends between the stops on either side', () {
      expect(_at(75), Color.lerp(_mid, _high, 0.5));
      expect(_at(30), Color.lerp(_low, _mid, 0.2));
      expect(_at(10), Color.lerp(_critical, _low, 0.4));
    });
  });
}
