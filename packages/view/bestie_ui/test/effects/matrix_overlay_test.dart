import 'package:bestie_ui/bestie_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty, isNotEmpty;
import 'package:test/test.dart';

import 'effects_harness.dart';

/// Below one in two hundred, so every empty column starts a drop.
double _spawning() => 0.004;

Set<int> _rowsIn(Map<String, Cell> cells, int column) => {
  for (final key in cells.keys)
    if (key.startsWith('$column,')) int.parse(key.split(',').last),
};

void main() {
  test('draws nothing and draws on no randomness without the rain', () async {
    final random = scriptedRandom(double: _spawning);
    const size = Size(4, 6);
    await testNocterm('no rain', size: size, (tester) async {
      await tester.pumpComponent(
        themed(appThemeDefault, MatrixOverlay(random: random)),
      );
      await pumpTicks(tester, 3);
      expect(drawnCells(tester, size), isEmpty);
    });
    verifyNever(random.nextDouble);
  });

  test(
    'each column drops a bright head trailed by three fading glyphs',
    () async {
      final random = scriptedRandom(double: _spawning, pick: 5);
      const size = Size(4, 8);
      await testNocterm('rain trail', size: size, (tester) async {
        await tester.pumpComponent(themed(neo, MatrixOverlay(random: random)));
        await pumpUntil(
          tester,
          () => _rowsIn(drawnCells(tester, size), 0).length == 4,
        );
        final cells = drawnCells(tester, size);
        for (var column = 0; column < size.width; column++) {
          expect(_rowsIn(cells, column), _rowsIn(cells, 0));
        }
        final rows = _rowsIn(cells, 0).toList()..sort();
        expect(rows.last - rows.first, 3);
        expect(cells.values.map((cell) => cell.char).toSet(), {
          String.fromCharCode(33 + 5),
        });
        final shades = [
          for (final row in rows.reversed) cells['0,$row']!.style.color,
        ];
        expect(shades.toSet(), hasLength(4));
      });
    },
  );

  test(
    'a trail that falls off the bottom frees its column for a new drop',
    () async {
      final random = scriptedRandom(double: _spawning);
      const size = Size(1, 3);
      await testNocterm('rain recycles', size: size, (tester) async {
        await tester.pumpComponent(themed(neo, MatrixOverlay(random: random)));
        await pumpUntil(
          tester,
          () => _rowsIn(drawnCells(tester, size), 0).contains(2),
        );
        await pumpUntil(
          tester,
          () => _rowsIn(drawnCells(tester, size), 0).isEmpty,
        );
        await pumpUntil(
          tester,
          () => _rowsIn(drawnCells(tester, size), 0).contains(0),
        );
        expect(_rowsIn(drawnCells(tester, size), 0), {0});
      });
    },
  );

  test('stops and clears when the theme loses its rain', () async {
    final random = scriptedRandom(double: _spawning);
    const size = Size(4, 6);
    await testNocterm('rain stops', size: size, (tester) async {
      final themes = ThemeSwitch(neo);
      await tester.pumpComponent(
        ThemeDriver(
          themes: themes,
          child: MatrixOverlay(random: random),
        ),
      );
      await pumpUntil(tester, () => drawnCells(tester, size).isNotEmpty);
      themes.show(appThemeDefault);
      await tester.pump();
      expect(drawnCells(tester, size), isEmpty);
      clearInteractions(random);
      await pumpTicks(tester, 3);
      verifyNever(random.nextDouble);
    });
  });

  test('a field with no room drops nothing', () async {
    final random = scriptedRandom(double: _spawning);
    await testNocterm('rain cramped', size: const Size(4, 6), (tester) async {
      await tester.pumpComponent(
        themed(
          neo,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 4,
              height: 0,
              child: MatrixOverlay(random: random),
            ),
          ),
        ),
      );
      await pumpTicks(tester, 3);
    });
    verifyNever(random.nextDouble);
  });

  test('stops ticking once it leaves the screen', () async {
    final random = scriptedRandom(double: _spawning);
    await testNocterm('rain unmounted', size: const Size(4, 6), (tester) async {
      await tester.pumpComponent(themed(neo, MatrixOverlay(random: random)));
      await pumpUntil(
        tester,
        () => drawnCells(tester, const Size(4, 6)).isNotEmpty,
      );
      await tester.pumpComponent(const SizedBox());
      clearInteractions(random);
      await pumpTicks(tester, 3);
    });
    verifyNever(random.nextDouble);
  });
}
