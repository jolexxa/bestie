import 'package:bestie_ui/bestie_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty, isNotEmpty;
import 'package:test/test.dart';

import 'effects_harness.dart';

const _size = Size(8, 5);

int _column(String key) => int.parse(key.split(',').first);

void main() {
  test('draws nothing and draws on no randomness without wind', () async {
    final random = scriptedRandom(double: () => 0.2);
    await testNocterm('no wind', size: _size, (tester) async {
      await tester.pumpComponent(
        themed(appThemeDefault, WindOverlay(random: random)),
      );
      await pumpTicks(tester, 3);
      expect(drawnCells(tester, _size), isEmpty);
    });
    verifyNever(random.nextDouble);
  });

  test('motes blow in from the left edge and ride the wind right, one '
      'shade per depth', () async {
    final shades = <Color?>{};
    final looks = <String>{};
    for (var depth = 0; depth < 3; depth++) {
      final random = scriptedRandom(double: () => 0.2, pick: depth);
      await testNocterm('wind depth $depth', size: _size, (tester) async {
        await tester.pumpComponent(
          themed(pasture, WindOverlay(random: random)),
        );
        await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);
        expect(drawnCells(tester, _size).keys.map(_column), contains(0));

        await pumpUntil(
          tester,
          () => drawnCells(
            tester,
            _size,
          ).keys.map(_column).any((column) => column >= _size.width - 1),
        );
        final cells = drawnCells(tester, _size).values;
        expect(cells.map((cell) => cell.style.color).toSet(), hasLength(1));
        await pumpTicks(tester, 4);
        shades.add(cells.first.style.color);
        looks.addAll(cells.map((cell) => cell.char));
      });
    }
    expect(shades, hasLength(3));
    expect(looks, {'.', '*'});
  });

  test('stops and clears when the theme loses its wind', () async {
    final random = scriptedRandom(double: () => 0.2);
    await testNocterm('wind stops', size: _size, (tester) async {
      final themes = ThemeSwitch(pasture);
      await tester.pumpComponent(
        ThemeDriver(
          themes: themes,
          child: WindOverlay(random: random),
        ),
      );
      await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);
      themes.show(appThemeDefault);
      await tester.pump();
      expect(drawnCells(tester, _size), isEmpty);
      clearInteractions(random);
      await pumpTicks(tester, 3);
      verifyNever(random.nextDouble);
    });
  });

  test('a field with no room blows nothing in', () async {
    final random = scriptedRandom(double: () => 0.2);
    await testNocterm('wind cramped', size: _size, (tester) async {
      await tester.pumpComponent(
        themed(
          pasture,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 0,
              height: 5,
              child: WindOverlay(random: random),
            ),
          ),
        ),
      );
      await pumpTicks(tester, 3);
    });
    verifyNever(random.nextDouble);
  });

  test('stops ticking once it leaves the screen', () async {
    final random = scriptedRandom(double: () => 0.2);
    await testNocterm('wind unmounted', size: _size, (tester) async {
      await tester.pumpComponent(themed(pasture, WindOverlay(random: random)));
      await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);
      await tester.pumpComponent(const SizedBox());
      clearInteractions(random);
      await pumpTicks(tester, 3);
    });
    verifyNever(random.nextDouble);
  });
}
