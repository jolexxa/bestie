import 'package:bestie_ui/bestie_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty, isNotEmpty;
import 'package:test/test.dart';

import 'effects_harness.dart';

const _size = Size(10, 3);

void main() {
  test('draws nothing and draws on no randomness without snow', () async {
    final random = scriptedRandom(double: () => 0.2);
    await testNocterm('no snow', size: _size, (tester) async {
      await tester.pumpComponent(
        themed(appThemeDefault, SnowOverlay(random: random)),
      );
      await pumpTicks(tester, 3);
      expect(drawnCells(tester, _size), isEmpty);
    });
    verifyNever(random.nextDouble);
  });

  test('flakes spawn on the top row and fall straight down, one glyph and '
      'shade per depth', () async {
    final looks = <String>{};
    final shades = <Color?>{};
    for (var depth = 0; depth < 3; depth++) {
      final random = scriptedRandom(double: () => 0.2, pick: depth);
      await testNocterm('snow depth $depth', size: _size, (tester) async {
        await tester.pumpComponent(
          themed(snowglobe, SnowOverlay(random: random)),
        );
        await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);
        final column = (0.2 * _size.width).floor();
        expect(drawnCells(tester, _size).keys, contains('$column,0'));

        await pumpUntil(
          tester,
          () => drawnCells(tester, _size).containsKey('$column,1'),
        );
        final cells = drawnCells(tester, _size);
        expect(cells.keys.every((key) => key.startsWith('$column,')), isTrue);
        expect(cells.values.map((cell) => cell.char).toSet(), hasLength(1));
        expect(
          cells.values.map((cell) => cell.style.color).toSet(),
          hasLength(1),
        );
        looks.add(cells.values.first.char);
        shades.add(cells.values.first.style.color);
      });
    }
    expect(looks, {'*', '.', '•'});
    expect(shades, hasLength(3));
  });

  test('flakes drift sideways now and then and melt off the sides', () async {
    final random = scriptedRandom(double: () => 0.1);
    await testNocterm('snow drift', size: _size, (tester) async {
      await tester.pumpComponent(
        themed(snowglobe, SnowOverlay(random: random)),
      );
      final start = (0.1 * _size.width).floor();
      await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);
      await pumpUntil(
        tester,
        () => drawnCells(tester, _size).keys.any(
          (key) => !key.startsWith('$start,'),
        ),
      );
      await pumpTicks(tester, 6);
      for (final key in drawnCells(tester, _size).keys) {
        expect(int.parse(key.split(',').first), lessThanOrEqualTo(start));
      }
    });
  });

  test('keeps snowing into another snowy theme, and stops and clears when '
      'the theme loses its snow', () async {
    final random = scriptedRandom(double: () => 0.2);
    await testNocterm('snow stops', size: _size, (tester) async {
      final themes = ThemeSwitch(snowglobe);
      await tester.pumpComponent(
        ThemeDriver(
          themes: themes,
          child: SnowOverlay(random: random),
        ),
      );
      await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);
      themes.show(santa);
      await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);

      themes.show(appThemeDefault);
      await tester.pump();
      expect(drawnCells(tester, _size), isEmpty);
      clearInteractions(random);
      await pumpTicks(tester, 3);
      verifyNever(random.nextDouble);
    });
  });

  test('a field with no room spawns nothing', () async {
    final random = scriptedRandom(double: () => 0.2);
    await testNocterm('snow cramped', size: _size, (tester) async {
      await tester.pumpComponent(
        themed(
          snowglobe,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 0,
              height: 3,
              child: SnowOverlay(random: random),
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
    await testNocterm('snow unmounted', size: _size, (tester) async {
      await tester.pumpComponent(
        themed(snowglobe, SnowOverlay(random: random)),
      );
      await pumpUntil(tester, () => drawnCells(tester, _size).isNotEmpty);
      await tester.pumpComponent(const SizedBox());
      clearInteractions(random);
      await pumpTicks(tester, 3);
    });
    verifyNever(random.nextDouble);
  });
}
