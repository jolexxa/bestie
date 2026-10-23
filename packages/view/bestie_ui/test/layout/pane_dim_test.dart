import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _ink = Color.fromRGB(200, 200, 200);
const _ground = Color.fromRGB(20, 20, 20);

Component _pane({required bool dimmed}) => PaneDim(
  dimmed: dimmed,
  color: _ground.withAlpha(128),
  child: const Text(
    'ab',
    style: TextStyle(color: _ink, backgroundColor: _ground),
  ),
);

void main() {
  group('PaneDim', () {
    test('leaves the child as it is while lit', () async {
      await testNocterm('lit', size: const Size(4, 1), (tester) async {
        await tester.pumpComponent(_pane(dimmed: false));

        expect(tester.terminalState.getCellAt(0, 0)!.style.color, _ink);
      });
    });

    test('blends its color over every cell while dimmed', () async {
      await testNocterm('dimmed', size: const Size(4, 1), (tester) async {
        await tester.pumpComponent(_pane(dimmed: true));

        final cell = tester.terminalState.getCellAt(0, 0)!.style;
        expect(cell.color, Color.alphaBlend(_ground.withAlpha(128), _ink));
        expect(screenText(tester), startsWith('ab'));
      });
    });
  });
}
