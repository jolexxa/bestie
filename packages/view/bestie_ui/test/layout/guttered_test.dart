import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

Component _guttered({
  required String glyph,
  required Color color,
  bool bold = false,
}) => Guttered(
  glyph: glyph,
  color: color,
  bold: bold,
  child: const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text('first'), Text('second'), Text('third')],
  ),
);

/// A gutter whose glyph and color change in place.
class _Restyling extends StatefulComponent {
  const _Restyling({super.key});

  @override
  State<_Restyling> createState() => _RestylingState();
}

class _RestylingState extends State<_Restyling> {
  String _glyph = '┃';
  Color _color = appThemeDefault.accent.text;
  bool _bold = false;

  void restyle(String glyph, Color color, {bool bold = false}) => setState(() {
    _glyph = glyph;
    _color = color;
    _bold = bold;
  });

  @override
  Component build(BuildContext context) =>
      _guttered(glyph: _glyph, color: _color, bold: _bold);
}

void main() {
  group('Guttered', () {
    test('paints its glyph on every row of the child, two cells before '
        'it', () async {
      await testNocterm('gutter', size: const Size(20, 4), (tester) async {
        final color = appThemeDefault.accent.text;
        await tester.pumpComponent(_guttered(glyph: '┃', color: color));

        expect(screenText(tester).split('\n').take(3), [
          '┃ first',
          '┃ second',
          '┃ third',
        ]);
        for (var row = 0; row < 3; row++) {
          expect(tester.terminalState.getCellAt(0, row)!.style.color, color);
        }
      });
    });

    test('repaints in place when its glyph or color changes', () async {
      await testNocterm('gutter update', size: const Size(20, 3), (
        tester,
      ) async {
        final gutter = GlobalKey<_RestylingState>();
        await tester.pumpComponent(_Restyling(key: gutter));

        gutter.currentState!.restyle('│', appThemeDefault.danger.solid);
        await tester.pump();
        expect(screenText(tester), startsWith('│ first'));
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.color,
          appThemeDefault.danger.solid,
        );

        gutter.currentState!.restyle(
          '│',
          appThemeDefault.danger.solid,
          bold: true,
        );
        await tester.pump();
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.fontWeight,
          FontWeight.bold,
        );
        expect(
          tester.terminalState.getCellAt(2, 0)!.style.fontWeight,
          isNot(FontWeight.bold),
        );
      });
    });

    test('keeps its two cells with a blank glyph', () async {
      await testNocterm('blank gutter', size: const Size(20, 3), (
        tester,
      ) async {
        await tester.pumpComponent(
          _guttered(glyph: ' ', color: appThemeDefault.accent.text),
        );
        expect(screenText(tester), startsWith('  first'));
      });
    });
  });
}
