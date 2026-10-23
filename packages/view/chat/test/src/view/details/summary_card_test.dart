import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/summary_card.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

final _t0 = DateTime(2024, 1, 1, 14, 30);
const _regular = Size(60, 30);

Component _card(
  ItemDetails details, {
  bool debug = false,
  DateTime? now,
  VoidCallback? onToggleDebug,
  bool showsDebugSwitch = true,
  bool focused = false,
  Color? fill,
  ThemeRole? pillAccent,
  Component? factsTrailing,
  Component? leading,
}) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: SizeClassProvider(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SummaryCard(
            details: details,
            debug: debug,
            now: now ?? _t0,
            onToggleDebug: onToggleDebug,
            showsDebugSwitch: showsDebugSwitch,
            focused: focused,
            fill: fill,
            pillAccent: pillAccent,
            factsTrailing: factsTrailing,
            leading: leading,
          ),
        ],
      ),
    ),
  ),
);

ItemDetails _tool({
  DetailAccent accent = DetailAccent.success,
  String title = 'Edited lib/a.dart',
  List<Measurement> measurements = const [],
  List<DetailSection>? raw = const [],
}) => ItemDetails(
  title: title,
  accent: accent,
  pill: const ToolPill(glyph: '✓', name: 'edit'),
  measurements: measurements,
  raw: raw,
);

List<String> _rows(NoctermTester tester) => screenText(tester).split('\n');

/// The column [text] starts at on [row].
int _columnOf(NoctermTester tester, int row, String text) =>
    _rows(tester)[row].indexOf(text);

TextStyle _styleAt(NoctermTester tester, int row, String text) =>
    tester.terminalState.getCellAt(_columnOf(tester, row, text), row)!.style;

void main() {
  group('SummaryCard', () {
    test('fills with the card surface and leads with the pill', () async {
      await testNocterm('card fill', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool()));

        final rows = _rows(tester);
        expect(rows[0].trim(), isEmpty);
        expect(rows[1], startsWith('  ✓ edit  Edited lib/a.dart'));
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.surfaceCard,
        );
      });
    });

    test('puts a lead a cell before the pill', () async {
      await testNocterm('card lead', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool(), leading: const Text('‹')));

        expect(_rows(tester)[1], startsWith(' ‹  ✓ edit  Edited lib/a.dart'));
      });
    });

    test('inks the title and pill in the role', () async {
      await testNocterm('role inks', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool(accent: DetailAccent.error)));

        final title = _styleAt(tester, 1, 'Edited');
        expect(title.color, appThemeDefault.danger.text);
        expect(title.fontWeight, FontWeight.bold);
        final pill = _styleAt(tester, 1, 'edit ');
        expect(pill.color, appThemeDefault.danger.onSolid);
        expect(pill.backgroundColor, appThemeDefault.danger.solid);
      });
    });

    test('reads neutral when the item carries no role', () async {
      await testNocterm('neutral inks', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool(accent: DetailAccent.muted)));

        expect(_styleAt(tester, 1, 'Edited').color, appThemeDefault.text);
        final pill = _styleAt(tester, 1, 'edit ');
        expect(pill.color, appThemeDefault.textSecondary);
        expect(pill.backgroundColor, appThemeDefault.surfaceSelected);
      });
    });

    test('shows a running pill while the model is writing', () async {
      await testNocterm('running pill', size: _regular, (tester) async {
        await tester.pumpComponent(
          _card(
            const ItemDetails(
              title: 'Reasoning',
              accent: DetailAccent.running,
              pill: RunningPill('RUNNING'),
            ),
          ),
        );

        expect(_rows(tester)[1], contains('RUNNING  Reasoning'));
        expect(
          _styleAt(tester, 1, 'RUNNING').backgroundColor,
          appThemeDefault.info.solid,
        );
      });
    });

    test('draws no pill for an item without one', () async {
      await testNocterm('no pill', size: _regular, (tester) async {
        await tester.pumpComponent(
          _card(
            const ItemDetails(title: 'Bestie', accent: DetailAccent.emphasis),
          ),
        );

        expect(_rows(tester)[1], startsWith(' Bestie'));
      });
    });

    test('truncates the title two cells before the switch column', () async {
      await testNocterm('title ellipsis', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool(title: 'word ' * 20)));

        final row = _rows(tester)[1];
        final ellipsis = row.indexOf('...');
        expect(ellipsis, greaterThan(0));
        final hintOverhang =
            SummaryCard.debugHint.width -
            Chip.widthOf(SummaryCard.debugOff, closable: false);
        expect(
          row.indexOf(SummaryCard.debugOff) - (ellipsis + 3),
          3 + hintOverhang,
        );
      });
    });

    test('puts the switch two cells in with its hint beneath, both '
        'flush right', () async {
      await testNocterm('switch', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool()));

        final rows = _rows(tester);
        final chipEnd =
            rows[1].indexOf(SummaryCard.debugOff) -
            pillPadding +
            Chip.widthOf(SummaryCard.debugOff, closable: false);
        expect(chipEnd, _regular.width - hintGap);
        expect(
          _columnOf(tester, 2, SummaryCard.debugHint.label) +
              SummaryCard.debugHint.label.length,
          chipEnd,
        );
        final key = _styleAt(tester, 2, SummaryCard.debugHint.key);
        expect(key.color, appThemeDefault.textFaint);
        expect(key.fontWeight, isNot(FontWeight.bold));
      });
    });

    test('flips debug from the switch', () async {
      await testNocterm('switch tap', size: _regular, (tester) async {
        var toggles = 0;
        await tester.pumpComponent(
          _card(_tool(), onToggleDebug: () => toggles++),
        );

        await tester.tap(_columnOf(tester, 1, 'Dbg'), 1);

        expect(toggles, 1);
      });
    });

    test('turns the switch to warning when debug is on', () async {
      await testNocterm('switch on', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool(), debug: true));

        expect(_rows(tester)[1], contains(SummaryCard.debugOn));
        final chip = _styleAt(tester, 1, 'Dbg');
        expect(chip.color, appThemeDefault.warning.onSolid);
        expect(chip.backgroundColor, appThemeDefault.warning.solid);
        expect(chip.fontWeight, FontWeight.bold);
      });
    });

    test('draws the switch inert when the row has no raw form', () async {
      await testNocterm('switch disabled', size: _regular, (tester) async {
        var toggles = 0;
        await tester.pumpComponent(
          _card(_tool(raw: null), debug: true, onToggleDebug: () => toggles++),
        );

        await tester.tap(_columnOf(tester, 1, 'Dbg'), 1);

        expect(toggles, 0);
        expect(_rows(tester)[1], contains(SummaryCard.debugOn));
        final chip = _styleAt(tester, 1, 'Dbg');
        expect(chip.color, appThemeDefault.textDisabled);
        expect(chip.backgroundColor, appThemeDefault.surfaceChip);
        expect(
          _styleAt(tester, 2, SummaryCard.debugHint.key).color,
          appThemeDefault.textDisabled,
        );
      });
    });

    test('leaves out the switch and its key when told to', () async {
      await testNocterm('switch hidden', size: _regular, (tester) async {
        await tester.pumpComponent(
          _card(
            _tool(
              title: 'x' * _regular.width.toInt(),
              measurements: [const Measurement.elapsed('2.4s')],
            ),
            showsDebugSwitch: false,
          ),
        );

        expect(screenText(tester), isNot(contains('Dbg')));
        expect(screenText(tester), isNot(contains(SummaryCard.debugHint.key)));
        expect(
          _rows(tester)[1].trimRight().length,
          _regular.width - hintGap,
          reason: 'the title takes the row the switch left',
        );
      });
    });

    test('drops facts whole from the right when they do not fit', () async {
      final details = _tool(
        measurements: [
          const Measurement.elapsed('2.4s'),
          const Measurement(value: 'exit 3'),
          const Measurement(value: '41.7', unit: 'tok/s'),
          const Measurement(value: '2:02 PM', label: 'at'),
        ],
      );
      await testNocterm('facts wide', size: _regular, (tester) async {
        await tester.pumpComponent(_card(details));

        expect(
          _rows(tester)[2],
          startsWith(' 2.4s   exit 3   41.7 tok/s   at 2:02 PM'),
        );
      });
      await testNocterm('facts narrow', size: const Size(34, 30), (
        tester,
      ) async {
        await tester.pumpComponent(_card(details));

        final facts = _rows(tester)[2];
        expect(facts, startsWith(' 2.4s   exit 3 '));
        expect(facts, isNot(contains('tok/s')));
        expect(facts, isNot(contains('PM')));
      });
    });

    test('counts a running fact up to now', () async {
      final details = _tool(measurements: [Measurement.running(_t0)]);
      await testNocterm('ticking', size: _regular, (tester) async {
        await tester.pumpComponent(
          _card(details, now: _t0.add(const Duration(seconds: 2))),
        );
        expect(_rows(tester)[2], contains('2s'));

        await tester.pumpComponent(
          _card(details, now: _t0.add(const Duration(seconds: 5))),
        );
        expect(_rows(tester)[2], contains('5s'));
      });
    });

    test('keeps to one row with no switch when short', () async {
      await testNocterm('short', size: const Size(60, 20), (tester) async {
        await tester.pumpComponent(
          _card(
            _tool(
              measurements: [const Measurement.elapsed('2.4s')],
            ),
          ),
        );

        final rows = _rows(tester);
        expect(rows[0], startsWith('  ✓ edit  Edited lib/a.dart'));
        expect(screenText(tester), isNot(contains('Dbg')));
        expect(screenText(tester), isNot(contains('2.4s')));
      });
    });

    test('lights when the pane holding it has the keys', () async {
      await testNocterm('focused fill', size: _regular, (tester) async {
        await tester.pumpComponent(_card(_tool(), focused: true));

        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.surfaceCardFocus,
        );
      });
    });

    test('takes a ground of its own over the card surface', () async {
      await testNocterm('own fill', size: _regular, (tester) async {
        await tester.pumpComponent(
          _card(_tool(), focused: true, fill: appThemeDefault.accent.subtle),
        );

        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.accent.subtle,
        );
      });
    });

    test('lets the pill wear a role of its own', () async {
      await testNocterm('pill role', size: _regular, (tester) async {
        await tester.pumpComponent(
          _card(
            _tool(accent: DetailAccent.emphasis),
            pillAccent: ThemeRole.success,
          ),
        );

        expect(
          _styleAt(tester, 1, 'Edited').color,
          appThemeDefault.accent.text,
        );
        final pill = _styleAt(tester, 1, 'edit ');
        expect(pill.backgroundColor, appThemeDefault.success.solid);
        expect(pill.color, appThemeDefault.success.onSolid);
      });
    });

    test('draws what trails the facts where the switch is not', () async {
      await testNocterm('facts trailing', size: _regular, (tester) async {
        await tester.pumpComponent(
          _card(
            _tool(
              measurements: [const Measurement.elapsed('2.4s')],
            ),
            showsDebugSwitch: false,
            factsTrailing: const Text('tail'),
          ),
        );

        expect(_rows(tester)[2].trim(), startsWith('2.4s'));
        expect(_rows(tester)[2].trimRight(), endsWith('tail'));
        expect(screenText(tester), isNot(contains('Dbg')));

        await tester.pumpComponent(
          _card(_tool(), factsTrailing: const Text('tail')),
        );
        expect(screenText(tester), contains('Dbg'));
        expect(screenText(tester), isNot(contains('tail')));
      });
    });
  });
}
