import 'package:bestie_chat_view/src/view/components/compaction_marker_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

CompactionMarkerTimelineItem _marker({required bool running}) =>
    CompactionMarkerTimelineItem(
      id: 'c',
      timestamp: DateTime(2026, 1, 1, 14, 5),
      summary: 'rolling memory',
      tokensBefore: 48210,
      running: running,
    );

void main() {
  group('CompactionMarkerView', () {
    test('settles to the tokens it folded and when', () async {
      await testNocterm('compaction settled', size: const Size(60, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(CompactionMarkerView(_marker(running: false))),
        );

        final row = tester.terminalState.getText().split('\n').first;
        expect(row, startsWith('${CompactionMarkerView.glyph} Compacted ~48k'));
        expect(row, contains('tokens ╌'));
        expect(row, endsWith('2:05 PM'));
        expect(
          tester.terminalState.getCellAt(0, 0)?.style.color,
          appThemeDefault.accent.text,
        );
      });
    });

    test('spins without a fact while it folds', () async {
      await testNocterm('compaction running', size: const Size(60, 2), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(CompactionMarkerView(_marker(running: true))),
        );

        final rows = tester.terminalState.getText().split('\n');
        expect(rows[0], contains('Compacting ~48k tokens… ╌'));
        expect(rows[0], endsWith('╌'));
        expect(rows[0], isNot(contains(CompactionMarkerView.glyph)));
        expect(rows[1].trim(), '');
        await tester.pumpComponent(const SizedBox());
      });
    });
  });
}
