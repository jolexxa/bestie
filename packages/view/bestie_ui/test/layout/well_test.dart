import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _fill = Color.fromRGB(1, 2, 3);

Component _well() => const SizeClassProvider(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [Well(color: _fill, child: Text('raw'))],
  ),
);

void main() {
  group('Well', () {
    for (final size in [referenceS, referenceM]) {
      test('fills with its color and pads like a card at $size', () async {
        await testNocterm('well $size', size: size, (tester) async {
          await tester.pumpComponent(_well());

          final columns = SizeClass.at(size).width.cardPaddingColumns;
          final rows = screenText(tester).split('\n');
          expect(rows[cardPaddingRows].indexOf('raw'), columns);
          expect(
            tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
            _fill,
          );
        });
      });
    }
  });
}
