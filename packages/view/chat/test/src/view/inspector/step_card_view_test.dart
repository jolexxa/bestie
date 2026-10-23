import 'package:bestie_chat_view/src/view/inspector/step_card_view.dart';
import 'package:bestie_chat_view/src/view/inspector/thread_card_frame.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

const _size = Size(50, 14);
final _when = DateTime.utc(2026);

Component _card(
  TimelineItem item, {
  bool cursored = false,
  bool barred = false,
}) {
  final shell = _MockShellUseCase();
  when(
    () => shell.watchShell(any(), agentId: any(named: 'agentId')),
  ).thenAnswer((_) => Stream.value(const ShellCallNone()));
  final tools = _MockToolsUseCase();
  when(
    () => tools.watchRecord(any(), agentId: any(named: 'agentId')),
  ).thenAnswer((_) => Stream.value(const ToolRecordNone()));
  return RepositoryProvider<ShellUseCase>.value(
    value: shell,
    child: RepositoryProvider<ToolsUseCase>.value(
      value: tools,
      child: AppTheme(
        data: appThemeDefault,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: SizeClassProvider(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StepCardView(
                  item: item,
                  agentId: 'primary',
                  cursored: cursored,
                  barred: barred,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

ToolActivityTimelineItem _tool({bool running = false}) =>
    ToolActivityTimelineItem(
      id: 't1',
      timestamp: _when,
      stat: BlockStat(startedAt: _when, endedAt: _when),
      toolCall: const ToolCallDefault(
        id: 'tc1',
        name: 'calculator',
        arguments: {'expression': '2+2'},
      ),
      labelTemplate: r'Calculated ${expression}',
      running: running,
      result: running
          ? null
          : const ToolCallSucceeded(
              callId: 'tc1',
              toolName: 'calculator',
              content: '4',
              elapsedMs: 35,
            ),
    );

List<String> _rows(NoctermTester tester) => screenText(tester).split('\n');

TextStyle _styleOf(NoctermTester tester, String text) {
  final rows = _rows(tester);
  final row = rows.indexWhere((line) => line.contains(text));
  return tester.terminalState.getCellAt(rows[row].indexOf(text), row)!.style;
}

void main() {
  group('StepCardView', () {
    test('tags a settled call, titles it, and says how long it took', () async {
      await testNocterm('step settled', size: _size, (tester) async {
        await tester.pumpComponent(_card(_tool()));

        final title = _rows(tester)[1];
        expect(title, contains('✓ calculator Calculated 2+2'));
        expect(title, contains('35ms ${StepCardView.opens}'));
        expect(_styleOf(tester, '✓').color, appThemeDefault.textMuted);
        expect(
          _styleOf(tester, 'Calculated').color,
          appThemeDefault.textSecondary,
        );
        expect(
          _styleOf(tester, StepCardView.opens).color,
          appThemeDefault.textFaint,
        );
        expect(_rows(tester)[4].trim(), '4');
      });
    });

    test('inks a running call as live and counts its time up', () async {
      await withClock(Clock.fixed(_when.add(const Duration(seconds: 2))), () {
        return testNocterm('step running', size: _size, (tester) async {
          await tester.pumpComponent(_card(_tool(running: true)));

          final title = _rows(tester)[1];
          expect(title, contains('calculator Calculated 2+2'));
          expect(title, contains('2s ${StepCardView.opens}'));
          expect(
            _styleOf(tester, 'calculator').color,
            appThemeDefault.info.text,
          );
        });
      });
    });

    test('spins for a step that has no tool yet', () async {
      await testNocterm('step draft', size: _size, (tester) async {
        await tester.pumpComponent(
          _card(ToolCallDraftTimelineItem(id: 'd1', timestamp: _when)),
        );

        final title = _rows(tester)[1];
        expect(title, contains('Tool call'));
        expect(title, isNot(contains('—')));
        expect(title.trim(), endsWith(StepCardView.opens));
        expect(title.trim().length, greaterThan('Tool call ›'.length));
      });
    });

    test('leaves the tag off a step that carries no status', () async {
      await testNocterm('step notice', size: _size, (tester) async {
        await tester.pumpComponent(
          _card(NoticeTimelineItem(id: 'n1', timestamp: _when, text: 'Hey')),
        );

        expect(_rows(tester)[1].trim(), startsWith('System'));
      });
    });

    test('bars the cursored card while the pane has the keys', () async {
      await testNocterm('step bar', size: _size, (tester) async {
        await tester.pumpComponent(
          _card(_tool(), cursored: true, barred: true),
        );

        expect(
          tester.terminalState.getCellAt(0, 1)!.char,
          ThreadCardFrame.bar,
        );
      });
    });
  });
}
