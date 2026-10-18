import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _pane = Size(40, 10);

Component _table(List<DetailRowData> rows) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [DetailTable(rows: rows)],
    ),
  ),
);

List<String> _rows(NoctermTester tester) => screenText(tester).split('\n');

void main() {
  group('DetailTable', () {
    test('pads every key to the widest one', () async {
      await testNocterm('table columns', size: _pane, (tester) async {
        await tester.pumpComponent(
          _table(const [
            DetailRowData('model', 'qwen'),
            DetailRowData('provider', 'openrouter'),
          ]),
        );

        final rows = _rows(tester);
        const valueColumn = 'provider'.length + DetailTable.keyGap;
        expect(rows[0].indexOf('qwen'), valueColumn);
        expect(rows[1].indexOf('openrouter'), valueColumn);
      });
    });

    test(
      'stacks every key above its value when values get too narrow',
      () async {
        const keys = 'command'.length + DetailTable.keyGap;
        final narrow = Size((keys + DetailTable.valueMin - 1).toDouble(), 10);
        await testNocterm('stacked table', size: narrow, (tester) async {
          await tester.pumpComponent(
            _table(const [
              DetailRowData('command', 'ls'),
              DetailRowData('cwd', 'repo'),
            ]),
          );

          expect(_rows(tester).take(4).map((row) => row.trimRight()), [
            'command',
            '${' ' * DetailTable.hangingIndent}ls',
            'cwd',
            '${' ' * DetailTable.hangingIndent}repo',
          ]);
        });
      },
    );

    test('keeps the columns while values keep their minimum', () async {
      const keys = 'command'.length + DetailTable.keyGap;
      final wide = Size((keys + DetailTable.valueMin).toDouble(), 10);
      await testNocterm('column table', size: wide, (tester) async {
        await tester.pumpComponent(
          _table(const [DetailRowData('command', 'ls')]),
        );

        expect(_rows(tester).first.indexOf('ls'), keys);
      });
    });

    test('draws keys muted and values in text, with no stripes', () async {
      await testNocterm('table colors', size: _pane, (tester) async {
        await tester.pumpComponent(
          _table(const [
            DetailRowData('a', 'one'),
            DetailRowData('b', 'two'),
          ]),
        );

        TextStyle styleAt(int x, int y) =>
            tester.terminalState.getCellAt(x, y)!.style;
        expect(styleAt(0, 0).color, appThemeDefault.textMuted);
        expect(styleAt(3, 0).color, appThemeDefault.text);
        expect(styleAt(3, 1).backgroundColor, styleAt(3, 0).backgroundColor);
      });
    });

    test('takes a value color when given one', () async {
      await testNocterm('table value color', size: _pane, (tester) async {
        final red = appThemeDefault.danger.text;
        await tester.pumpComponent(
          _table([DetailRowData('a', 'one', color: red)]),
        );

        expect(tester.terminalState.getCellAt(3, 0)!.style.color, red);
      });
    });

    test('hangs a wrapped value under the value column', () async {
      await testNocterm('table hang', size: _pane, (tester) async {
        await tester.pumpComponent(
          _table([DetailRowData('cmd', 'x' * 50)]),
        );

        final rows = _rows(tester);
        const valueColumn = 'cmd'.length + DetailTable.keyGap;
        expect(rows[1].indexOf('x'), valueColumn);
      });
    });

    test('puts a key past the cap on its own row', () async {
      await testNocterm('table long key', size: _pane, (tester) async {
        final key = 'k' * (DetailTable.keyMax + 1);
        await tester.pumpComponent(
          _table([
            const DetailRowData('a', 'short'),
            DetailRowData(key, 'value'),
          ]),
        );

        final rows = _rows(tester);
        expect(rows[0].indexOf('short'), 1 + DetailTable.keyGap);
        expect(rows[1].trim(), key);
        expect(rows[2].indexOf('value'), DetailTable.hangingIndent);
      });
    });
  });
}
