import 'package:bestie_chat_view/src/state/inspector/inspector.dart';
import 'package:bestie_chat_view/src/view/details/back_link.dart';
import 'package:bestie_chat_view/src/view/inspector/inspector_pane.dart';
import 'package:bestie_chat_view/src/view/inspector/turn_view.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:platform_repository/platform_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

const _size = Size(60, 24);
final _when = DateTime.utc(2026);

MessageTimelineItem _message(
  String id,
  Role role,
  String text, {
  int turn = 1,
}) => MessageTimelineItem(
  id: id,
  role: role,
  timestamp: _when,
  responseId: turn,
  blocks: [
    TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text),
  ],
);

ToolActivityTimelineItem _tool(
  String id, {
  int turn = 1,
  bool running = false,
}) => ToolActivityTimelineItem(
  id: id,
  timestamp: _when,
  stat: BlockStat(startedAt: _when, endedAt: _when),
  toolCall: ToolCallDefault(id: 'tc-$id', name: 'grep', arguments: {}),
  labelTemplate: 'Searched $id',
  responseId: turn,
  running: running,
);

final _settled = <TimelineItem>[
  _message('p1', Role.user, 'hi there'),
  _tool('s1'),
  _message('r1', Role.assistant, 'Hello! How can I help?'),
];

/// A settled exchange, then a prompt still being answered.
final _withLive = <TimelineItem>[
  ..._settled,
  _message('p2', Role.user, 'and then?', turn: 2),
  _tool('s2', turn: 2, running: true),
];

class _Harness {
  _Harness(List<TimelineItem> items) {
    when(
      () => shell.watchShell(any(), agentId: any(named: 'agentId')),
    ).thenAnswer((_) => Stream.value(const ShellCallNone()));
    when(
      () => tools.watchRecord(any(), agentId: any(named: 'agentId')),
    ).thenAnswer((_) => Stream.value(const ToolRecordNone()));
    logic.input(TimelineReshaped(ConversationTimeline.of(items)));
  }

  final logic = InspectorLogic()..start();
  final shell = _MockShellUseCase();
  final tools = _MockToolsUseCase();
  final platform = _MockOSPlatformRepository();
  final thread = ViewportListScrollController();
  final details = AutoScrollController();
  int backs = 0;
  int lives = 0;
  final cards = <int>[];

  Component pane({bool focused = false}) =>
      RepositoryProvider<ShellUseCase>.value(
        value: shell,
        child: RepositoryProvider<ToolsUseCase>.value(
          value: tools,
          child: RepositoryProvider<OSPlatformRepository>.value(
            value: platform,
            child: AppTheme(
              data: appThemeDefault,
              child: TuiTheme(
                data: appThemeDefault.tui,
                child: SizeClassProvider(
                  child: InspectorPane(
                    inspector: logic.value,
                    agentId: 'primary',
                    focused: focused,
                    threadController: thread,
                    detailsController: details,
                    onCardCursor: cards.add,
                    onActivateCard: () {},
                    onFollowChanged: ({required following}) {},
                    onBack: () => backs++,
                    onGoLive: () => lives++,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  void dispose() {
    logic.dispose();
    thread.dispose();
    details.dispose();
  }
}

List<String> _rows(NoctermTester tester) =>
    screenText(tester).split('\n').map((row) => row.trimRight()).toList();

Cell _cellOf(NoctermTester tester, String text) {
  final rows = _rows(tester);
  final row = rows.indexWhere((line) => line.contains(text));
  return tester.terminalState.getCellAt(rows[row].indexOf(text), row)!;
}

void main() {
  late _Harness harness;

  tearDown(() => harness.dispose());

  group('InspectorPane', () {
    test('asks for a message while there is nothing to read', () async {
      harness = _Harness(const []);
      await testNocterm('pane empty', size: _size, (tester) async {
        await tester.pumpComponent(harness.pane());

        expect(screenText(tester), contains(InspectorPane.placeholder));
        final cell = _cellOf(tester, InspectorPane.placeholder);
        expect(cell.style.color, appThemeDefault.textMuted);
        expect(cell.style.backgroundColor, appThemeDefault.surfaceInspector);
      });
    });

    test('draws a turn as its thread', () async {
      harness = _Harness(_settled);
      await testNocterm('pane turn', size: _size, (tester) async {
        await tester.pumpComponent(harness.pane());

        expect(screenText(tester), contains(TurnView.responseTitle));
        expect(screenText(tester), contains('Searched s1'));
        expect(screenText(tester), isNot(contains(BackLink.hint.label)));
        expect(screenText(tester), isNot(contains(InspectorPane.liveJump)));
      });
    });

    test('draws a row picked from the chat with no way back', () async {
      harness = _Harness(_settled)..logic.input(const ShowSelection(1));
      await testNocterm('pane item', size: _size, (tester) async {
        await tester.pumpComponent(harness.pane());

        expect(screenText(tester), contains('Searched s1'));
        expect(screenText(tester), isNot(contains(TurnView.responseTitle)));
        expect(screenText(tester), isNot(contains(BackLink.hint.label)));
      });
    });

    test(
      "draws a drilled step over its thread, out of the mouse's reach",
      () async {
        harness = _Harness(_settled)
          ..logic.input(const PlaceCursor(0))
          ..logic.input(const Activate());
        await testNocterm('pane drilled', size: _size, (tester) async {
          expect(harness.logic.value, isA<DrilledItemState>());
          await tester.pumpComponent(harness.pane(focused: true));
          expect(_rows(tester)[0].trimLeft(), startsWith(BackLink.hint.key));
          expect(screenText(tester), contains('Searched s1'));
          expect(screenText(tester), isNot(contains(TurnView.responseTitle)));
          expect(
            _cellOf(tester, 'Searched').style.backgroundColor,
            appThemeDefault.surfaceCardFocus,
          );

          for (var row = 1; row < _size.height.toInt(); row++) {
            await tester.tap(10, row);
          }
          expect(harness.cards, isEmpty);

          await tester.tap(_rows(tester)[0].indexOf(BackLink.hint.label), 0);
          expect(harness.backs, 1);
        });
      },
    );

    test(
      'offers the live turn while reading another, and jumps on a click',
      () async {
        harness = _Harness(_withLive)..logic.input(const ShowSelection(0));
        await testNocterm('pane live jump', size: _size, (tester) async {
          await tester.pumpComponent(harness.pane());

          final rows = _rows(tester);
          final last = rows.lastIndexWhere(
            (row) => row.contains(InspectorPane.liveJump),
          );
          expect(last, _size.height.toInt() - 1);
          expect(
            rows[last].indexOf(InspectorPane.liveJump) +
                InspectorPane.liveJump.length +
                1,
            _size.width.toInt() - ScrollableShell.railInset,
          );
          final cell = _cellOf(tester, InspectorPane.liveJump);
          expect(cell.style.backgroundColor, appThemeDefault.accent.solid);
          expect(cell.style.color, appThemeDefault.accent.onSolid);
          expect(cell.style.fontWeight, FontWeight.bold);

          await tester.tap(rows[last].indexOf(InspectorPane.liveJump), last);
          expect(harness.lives, 1);

          harness.logic.input(const GoLive());
          await tester.pumpComponent(harness.pane());
          expect(screenText(tester), isNot(contains(InspectorPane.liveJump)));
          expect(screenText(tester), contains('RUNNING'));
        });
      },
    );
  });
}
