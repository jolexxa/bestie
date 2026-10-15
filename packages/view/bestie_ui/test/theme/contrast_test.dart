import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// A text-on-background pair and the Lc the apca-w3 package publishes for it.
class _ReferencePair {
  const _ReferencePair(this.text, this.background, this.lc);

  final Color text;
  final Color background;
  final double lc;
}

/// The APCA port is checked against the reference pairs the apca-w3 package
/// publishes, so a drifted constant shows up as a wrong Lc, not a wrong theme.
void main() {
  group('apcaOn', () {
    const pairs = <_ReferencePair>[
      _ReferencePair(Color(0x888888), Color(0xFFFFFF), 63.056469930209424),
      _ReferencePair(Color(0xFFFFFF), Color(0x888888), 68.54146436644962),
      _ReferencePair(Color(0x000000), Color(0xAAAAAA), 58.146262578561334),
      _ReferencePair(Color(0xAAAAAA), Color(0x000000), 56.24113336839742),
      _ReferencePair(Color(0x112233), Color(0xDDEEFF), 91.66830811481631),
      _ReferencePair(Color(0xDDEEFF), Color(0x112233), 93.06770049484275),
      _ReferencePair(Color(0x112233), Color(0x444444), 8.32326136957393),
      _ReferencePair(Color(0x444444), Color(0x112233), 7.526878460278154),
    ];

    for (final pair in pairs) {
      test('${pair.text} on ${pair.background} is Lc ${pair.lc.round()}', () {
        expect(pair.text.apcaOn(pair.background), closeTo(pair.lc, 1e-9));
      });
    }

    test('the same color twice has no contrast', () {
      expect(const Color(0x808080).apcaOn(const Color(0x808080)), 0);
    });

    test('a near-identical pair clips to zero', () {
      expect(const Color(0x808080).apcaOn(const Color(0x828282)), 0);
    });
  });
}
