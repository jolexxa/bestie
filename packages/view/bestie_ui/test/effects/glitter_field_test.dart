import 'dart:math';

import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart' hide isNotEmpty;
import 'package:test/test.dart';

const _size = Size(20, 2);

Component _field(int tick, Random random, {GlitterPalette? palette}) =>
    AppTheme(
      data: appThemeDefault,
      child: TuiTheme(
        data: appThemeDefault.tui,
        child: GlitterField(
          tick: tick,
          random: random,
          palette: palette == null ? null : (_) => palette,
        ),
      ),
    );

/// Drives one field in place, the way an animating owner does.
class _Driven extends StatefulComponent {
  const _Driven({required this.frames});

  final Frames frames;

  @override
  State<_Driven> createState() => _DrivenState();
}

class _DrivenState extends State<_Driven> {
  @override
  void initState() {
    super.initState();
    component.frames.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    component.frames.removeListener(_changed);
    super.dispose();
  }

  @override
  Component build(BuildContext context) => _field(
    component.frames.tick,
    component.frames.random,
    palette: component.frames.palette,
  );
}

/// The tick and palette a driven field shows, changed from the test.
class Frames extends ChangeNotifier {
  Frames(this.random);

  final Random random;
  int tick = 0;
  GlitterPalette? palette;

  void show({required int tick, GlitterPalette? palette}) {
    this.tick = tick;
    this.palette = palette;
    notifyListeners();
  }
}

List<Cell?> _cells(NoctermTester tester) => [
  for (var y = 0; y < _size.height; y++)
    for (var x = 0; x < _size.width; x++) tester.terminalState.getCellAt(x, y),
];

void main() {
  final palette = GlitterPalette.of(appThemeDefault);

  test('repaints in place as its tick and palette move', () async {
    await testNocterm('glitter driven', size: _size, (tester) async {
      final frames = Frames(Random(7));
      await tester.pumpComponent(_Driven(frames: frames));
      final resting = _cells(tester).map((cell) => cell?.char).toList();

      frames.show(tick: 1);
      await tester.pump();
      expect(_cells(tester).map((cell) => cell?.char), isNot(resting));

      final danger = GlitterPalette.role(
        appThemeDefault.danger,
        text: appThemeDefault.text,
      );
      frames.show(tick: 1, palette: danger);
      await tester.pump();
      expect(_cells(tester).first?.style.backgroundColor, danger.fill);

      frames.show(tick: 1, palette: danger);
      await tester.pump();
      expect(_cells(tester).first?.style.backgroundColor, danger.fill);
    });
  });

  test('finds a free cell past the taken ones', () async {
    // Two sparkles on a strip just wide enough for them: spawns collide.
    const width = glitterCellsPerSparkle * 2;
    await testNocterm('glitter crowded', size: Size(width.toDouble(), 1), (
      tester,
    ) async {
      final frames = Frames(Random(1));
      await tester.pumpComponent(_Driven(frames: frames));
      for (var tick = 1; tick < 80; tick++) {
        frames.show(tick: tick);
        await tester.pump();
      }
      for (var x = 0; x < width; x++) {
        expect(
          glitterGlyphs,
          contains(tester.terminalState.getCellAt(x, 0)?.char),
        );
      }
    });
  });

  test('tick zero is the untouched resting field', () async {
    await testNocterm('glitter rest', size: _size, (tester) async {
      await tester.pumpComponent(_field(0, Random(7)));
      for (final cell in _cells(tester)) {
        expect(cell?.char, glitterGlyphs.first);
        expect(cell?.style.color, palette.resting);
        expect(cell?.style.backgroundColor, palette.fill);
      }
    });
  });

  test('ticks scatter sparkles that never leave the primary fill', () async {
    await testNocterm('glitter sparkle', size: _size, (tester) async {
      await tester.pumpComponent(_field(0, Random(7)));
      await tester.pumpComponent(_field(1, Random(7)));
      final cells = _cells(tester);
      final lit = cells.where((cell) => cell?.char != glitterGlyphs.first);
      expect(lit, isNotEmpty);
      for (final cell in cells) {
        expect(glitterGlyphs, contains(cell?.char));
        expect(cell?.style.backgroundColor, palette.fill);
      }
    });
  });

  test('the same seed and tick paint the same frame', () async {
    await testNocterm('glitter still', size: _size, (tester) async {
      await tester.pumpComponent(_field(5, Random(3)));
      final first = _cells(tester).map((cell) => cell?.char).toList();
      await tester.pumpComponent(_field(5, Random(3)));
      expect(_cells(tester).map((cell) => cell?.char).toList(), first);
    });
  });

  test('one sparkle at a time climbs to its peak and fades', () async {
    await testNocterm('glitter life', size: const Size(10, 1), (tester) async {
      // Ten cells keep exactly one sparkle alive at a time.
      final random = Random(11);
      final glyphsSeen = <String>{};
      const life = glitterRestTicks + glitterRiseTicks + glitterFallTicks;
      for (var tick = 1; tick <= life * 3; tick++) {
        await tester.pumpComponent(_field(tick, random));
        final lit = tester.terminalState
            .getText()
            .trim()
            .split('')
            .where((glyph) => glyph != glitterGlyphs.first)
            .toList();
        expect(lit, hasLength(lessThanOrEqualTo(1)));
        glyphsSeen.addAll(lit);
      }
      expect(glyphsSeen, containsAll(glitterGlyphs.skip(1)));
    });
  });

  test('palette is one hue in three tones', () {
    final accent = appThemeDefault.accent;
    expect(palette.fill, accent.solid);
    expect(palette.resting, Color.lerp(accent.solid, accent.onSolid, 0.3));
    expect(
      palette.rising,
      Color.lerp(accent.solid, appThemeDefault.text, 0.5),
    );
    expect(palette.peak, appThemeDefault.text);
    expect(palette.at(0), palette.resting);
    expect(palette.at(3), palette.peak);
    expect(palette, GlitterPalette.of(appThemeDefault));
    expect(palette.hashCode, GlitterPalette.of(appThemeDefault).hashCode);
  });

  test('the secondary palette is the same three tones on info', () {
    final live = GlitterPalette.secondary(appThemeDefault);
    expect(
      live,
      GlitterPalette.role(appThemeDefault.info, text: appThemeDefault.text),
    );
    expect(live.fill, appThemeDefault.info.solid);
    expect(live, isNot(palette));
  });

  test('the error palette is the same three tones on danger', () {
    final alarm = GlitterPalette.error(appThemeDefault);
    expect(
      alarm,
      GlitterPalette.role(appThemeDefault.danger, text: appThemeDefault.text),
    );
    expect(alarm.fill, appThemeDefault.danger.solid);
    expect(alarm, isNot(palette));
  });

  test('a field takes the palette it is handed', () async {
    await testNocterm('secondary field', size: const Size(12, 2), (
      tester,
    ) async {
      await tester.pumpComponent(
        AppTheme(
          data: appThemeDefault,
          child: TuiTheme(
            data: appThemeDefault.tui,
            child: GlitterField(
              tick: 0,
              random: Random(1),
              palette: GlitterPalette.secondary,
            ),
          ),
        ),
      );
      expect(
        tester.terminalState.getCellAt(3, 1)?.style.backgroundColor,
        appThemeDefault.info.solid,
      );
    });
  });
}
