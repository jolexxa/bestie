import 'package:bestie_chat_view/src/view/components/reasoning_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

final _t0 = DateTime.utc(2026);

void main() {
  group('ReasoningRow', () {
    test('shows the elapsed time once settled', () async {
      await testNocterm('reasoning settled', (tester) async {
        await tester.pumpComponent(
          _themed(
            ReasoningRow(
              running: false,
              stat: BlockStat(
                startedAt: _t0,
                endedAt: _t0.add(const Duration(milliseconds: 1200)),
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('Thought for 1.2s'));
      });
    });

    test('shows the rolling summary alone while live', () async {
      await testNocterm('reasoning live summary', (tester) async {
        await tester.pumpComponent(
          _themed(
            const ReasoningRow(
              stat: null,
              running: true,
              snippet: 'checking facts',
            ),
          ),
        );
        expect(tester.terminalState, containsText('checking facts'));
        expect(tester.terminalState, isNot(containsText('Thinking…')));
      });
    });

    test('falls back to Thinking… while live without a summary', () async {
      await testNocterm('reasoning live no summary', (tester) async {
        await tester.pumpComponent(
          _themed(
            const ReasoningRow(stat: null, running: true),
          ),
        );
        expect(tester.terminalState, containsText('▸ Thinking…'));
      });
    });

    test('draws a prefill bar under Thinking… while reprocessing', () async {
      await testNocterm('reasoning prefill bar', (tester) async {
        await tester.pumpComponent(
          _themed(
            const ReasoningRow(stat: null, running: true, prefillFraction: 0.5),
          ),
        );
        expect(tester.terminalState, containsText('Thinking…'));
        expect(tester.terminalState, containsText('█'));
      });
    });

    test('keeps to one row with an ellipsis when squeezed', () async {
      await testNocterm('reasoning squeezed', size: const Size(12, 2), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            ReasoningRow(
              running: false,
              stat: BlockStat(
                startedAt: _t0,
                endedAt: _t0.add(const Duration(milliseconds: 1200)),
              ),
            ),
          ),
        );

        final rows = tester.terminalState.getText().split('\n');
        expect(rows[0], endsWith('…'));
        expect(rows[1].trim(), '');
      });
    });

    test('shows no prefill bar without a fraction', () async {
      await testNocterm('reasoning no bar', (tester) async {
        await tester.pumpComponent(
          _themed(
            const ReasoningRow(stat: null, running: true),
          ),
        );
        expect(tester.terminalState, isNot(containsText('█')));
      });
    });
    test('says only Thought when nothing was timed', () async {
      await testNocterm('thought untimed', (tester) async {
        await tester.pumpComponent(
          _themed(const ReasoningRow(stat: null, running: false)),
        );
        expect(tester.terminalState, containsText('▸ Thought'));
        expect(tester.terminalState, isNot(containsText('Thought for')));
      });
    });

    test('offers Esc Stop while it thinks in a turn Esc stops', () async {
      var stops = 0;
      await testNocterm('reasoning stop', size: const Size(40, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            ReasoningRow(stat: null, running: true, onStop: () => stops++),
          ),
        );
        final text = tester.terminalState.getText().trimRight();
        expect(text, endsWith('Esc Stop'));
        await tester.tap(text.indexOf('Stop'), 0);
        expect(stops, 1);
      });
    });

    test('drops Esc Stop once settled', () async {
      await testNocterm('reasoning settled no stop', (tester) async {
        await tester.pumpComponent(
          _themed(
            ReasoningRow(
              running: false,
              onStop: () {},
              stat: BlockStat(startedAt: _t0, endedAt: _t0),
            ),
          ),
        );
        expect(tester.terminalState, isNot(containsText('Esc')));
      });
    });
  });
}
