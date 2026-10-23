import 'package:bestie_chat_view/src/view/components/tool_call_draft_item_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

final _item = ToolCallDraftTimelineItem(
  id: 'live-tool-draft',
  timestamp: DateTime.utc(2025),
);

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

void main() {
  group('ToolCallDraftItemView', () {
    test('draws the flowing dots across the stub row', () async {
      await testNocterm('tool call draft', size: const Size(24, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_themed(ToolCallDraftItemView(_item)));

        final text = tester.terminalState.getText();
        expect(text, startsWith('· ···'));
      });
    });

    test('keeps the dots moving', () async {
      await testNocterm('tool call draft moving', size: const Size(24, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_themed(ToolCallDraftItemView(_item)));
        final first = tester.terminalState.getText();

        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        expect(tester.terminalState.getText(), isNot(first));
      });
    });

    test('offers Esc Stop while the turn can be stopped', () async {
      var stops = 0;
      await testNocterm('tool call draft stop', size: const Size(24, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(ToolCallDraftItemView(_item, onStop: () => stops++)),
        );
        final text = tester.terminalState.getText().trimRight();
        expect(text, endsWith('Esc Stop'));
        await tester.tap(text.indexOf('Stop'), 0);
        expect(stops, 1);
      });
    });
  });
}
