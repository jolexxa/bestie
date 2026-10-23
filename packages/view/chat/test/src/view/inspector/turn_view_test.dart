import 'package:bestie_chat_view/src/state/inspector/inspector.dart';
import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_chat_view/src/view/inspector/thread_card_frame.dart';
import 'package:bestie_chat_view/src/view/inspector/turn_view.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty, isNotEmpty;
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

/// Whether the pane has the keys, told to the view as it changes.
class _Focus extends ChangeNotifier implements ValueListenable<bool> {
  bool _value = false;

  @override
  bool get value => _value;

  set value(bool focused) {
    _value = focused;
    notifyListeners();
  }
}

/// Tall enough for the header's facts row.
const _size = Size(60, 32);
final _when = DateTime.utc(2026);

MessageTimelineItem _message(String id, Role role, String text) =>
    MessageTimelineItem(
      id: id,
      role: role,
      timestamp: _when,
      responseId: 1,
      blocks: [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text),
      ],
    );

ToolActivityTimelineItem _tool(String id, {bool running = false}) =>
    ToolActivityTimelineItem(
      id: id,
      timestamp: _when,
      stat: BlockStat(startedAt: _when, endedAt: _when),
      toolCall: ToolCallDefault(id: 'tc-$id', name: 'grep', arguments: {}),
      labelTemplate: 'Searched $id',
      responseId: 1,
      running: running,
      result: running
          ? null
          : ToolCallSucceeded(
              callId: 'tc-$id',
              toolName: 'grep',
              content: 'found',
              elapsedMs: 35,
            ),
    );

/// One settled exchange: prompt, [steps] tool calls, reply.
List<TimelineItem> _settled({int steps = 2}) => [
  _message('p1', Role.user, 'hi there'),
  for (var step = 0; step < steps; step++) _tool('s$step'),
  _message('r1', Role.assistant, 'Hello! How can I help?'),
];

/// A prompt with [steps] tool calls, the last still running.
List<TimelineItem> _live({int steps = 2}) => [
  _message('p1', Role.user, 'hi there'),
  for (var step = 0; step < steps; step++)
    _tool('s$step', running: step == steps - 1),
];

/// Everything the view reads, around an inspector showing the items given.
/// The view is rebuilt in place, as the page rebuilds it, so a change
/// reaches it as an update rather than a fresh mount.
class _Harness {
  _Harness(List<TimelineItem> items, {int? select}) {
    when(
      () => shell.watchShell(any(), agentId: any(named: 'agentId')),
    ).thenAnswer((_) => Stream.value(const ShellCallNone()));
    when(
      () => tools.watchRecord(any(), agentId: any(named: 'agentId')),
    ).thenAnswer((_) => Stream.value(const ToolRecordNone()));
    logic.input(TimelineReshaped(ConversationTimeline.of(items)));
    if (select != null) logic.input(ShowSelection(select));
  }

  final logic = InspectorLogic()..start();
  final shell = _MockShellUseCase();
  final tools = _MockToolsUseCase();
  final controller = ViewportListScrollController();
  final focused = _Focus();
  final cursors = <int>[];
  int activations = 0;
  final follows = <bool>[];

  TurnViewState get state => logic.value as TurnViewState;

  /// The view, rebuilt whenever [focused] changes or [refresh] is called.
  late final Component view = RepositoryProvider<ShellUseCase>.value(
    value: shell,
    child: RepositoryProvider<ToolsUseCase>.value(
      value: tools,
      child: AppTheme(
        data: appThemeDefault,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: SizeClassProvider(
            child: ValueListenableBuilder<bool>(
              valueListenable: focused,
              builder: (context, focused, _) => TurnView(
                state: state,
                agentId: 'primary',
                focused: focused,
                controller: controller,
                onCardCursor: cursors.add,
                onActivateCard: () => activations++,
                onFollowChanged: ({required following}) {
                  follows.add(following);
                  if (!following) {
                    logic.input(PlaceCursor(controller.lastVisibleIndex ?? 0));
                  }
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Rebuilds the view over the inspector as it now stands.
  Future<void> refresh(NoctermTester tester) async {
    focused.notifyListeners();
    await tester.pump();
    await tester.pump();
  }

  void dispose() {
    logic.dispose();
    controller.dispose();
    focused.dispose();
  }
}

List<String> _rows(NoctermTester tester) =>
    screenText(tester).split('\n').map((row) => row.trimRight()).toList();

int _rowOf(NoctermTester tester, String text) =>
    _rows(tester).indexWhere((row) => row.contains(text));

Cell _cellOf(NoctermTester tester, String text) {
  final row = _rowOf(tester, text);
  return tester.terminalState.getCellAt(_rows(tester)[row].indexOf(text), row)!;
}

Future<void> _wheel(
  NoctermTester tester,
  MouseButton direction, {
  int notches = 6,
}) async {
  for (var notch = 0; notch < notches; notch++) {
    await tester.sendMouseEvent(
      MouseEvent(button: direction, x: 10, y: 12, pressed: true),
    );
  }
  await tester.pump();
}

void main() {
  late _Harness harness;

  tearDown(() => harness.dispose());

  group('TurnView', () {
    test('heads a settled turn as done, read from the reply', () async {
      harness = _Harness(_settled());
      await testNocterm('turn done', size: _size, (tester) async {
        await tester.pumpComponent(harness.view);

        final rows = _rows(tester);
        expect(
          rows[1],
          contains(
            '✓ ${TurnView.doneLabel}  '
            '${TurnView.responseTitle}',
          ),
        );
        expect(rows[2], contains('at '));
        expect(
          _cellOf(tester, TurnView.doneLabel).style.backgroundColor,
          appThemeDefault.success.solid,
        );
        expect(
          _cellOf(tester, TurnView.responseTitle).style.color,
          appThemeDefault.accent.text,
        );
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.accent.subtle,
        );
        expect(
          _rowOf(tester, 'Searched s0'),
          lessThan(_rowOf(tester, 'Searched s1')),
        );
        expect(
          _rowOf(tester, 'Searched s1'),
          lessThan(_rowOf(tester, TimelineRole.agent.label)),
        );
        expect(screenText(tester), isNot(contains(TimelineRole.user.label)));
      });
    });

    test('reads the prompt face from the prompt', () async {
      harness = _Harness(_settled(), select: 0);
      await testNocterm('turn prompt', size: _size, (tester) async {
        await tester.pumpComponent(harness.view);

        expect(_rows(tester)[1], contains(TurnView.promptTitle));
        expect(
          _rowOf(tester, TimelineRole.user.label),
          lessThan(_rowOf(tester, 'Searched s0')),
        );
        expect(screenText(tester), isNot(contains(TimelineRole.agent.label)));
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.info.subtle,
        );
      });
    });

    test('heads a running turn as running and counts its steps', () async {
      harness = _Harness(_live());
      await withClock(Clock.fixed(_when.add(const Duration(seconds: 2))), () {
        return testNocterm('turn live', size: _size, (tester) async {
          await tester.pumpComponent(harness.view);

          final rows = _rows(tester);
          expect(rows[1], contains('RUNNING  ${TurnView.promptTitle}'));
          expect(rows[2], contains('took 2.0s'));
          expect(rows[2], contains('2 steps'));
          expect(
            tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
            appThemeDefault.info.subtle,
          );
        });
      });
    });

    test('lights the header while the pane has the keys', () async {
      harness = _Harness(_settled())..focused.value = true;
      await testNocterm('turn focused', size: _size, (tester) async {
        await tester.pumpComponent(harness.view);

        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          appThemeDefault.accent.subtleStrong,
        );
      });
    });

    test('bars the cursored card only while the pane has the keys', () async {
      harness = _Harness(_settled());
      await testNocterm('turn bar', size: _size, (tester) async {
        await tester.pumpComponent(harness.view);
        final reply = _rowOf(tester, TimelineRole.agent.label);
        expect(tester.terminalState.getCellAt(0, reply)!.char, ' ');
        expect(
          _cellOf(tester, TimelineRole.agent.label).style.backgroundColor,
          appThemeDefault.surfaceSelected,
        );

        harness.focused.value = true;
        await tester.pump();
        expect(
          tester.terminalState.getCellAt(0, reply)!.char,
          ThreadCardFrame.bar,
        );
        expect(
          tester.terminalState
              .getCellAt(0, _rowOf(tester, 'Searched s1'))!
              .char,
          ' ',
        );
      });
    });

    test(
      'a click puts the cursor on a card; a double click opens it',
      () async {
        harness = _Harness(_settled());
        await testNocterm('turn clicks', size: _size, (tester) async {
          await tester.pumpComponent(harness.view);
          final first = _rowOf(tester, 'Searched s0');

          await tester.tap(10, first);
          expect(harness.cursors, [0]);
          expect(harness.activations, 0);

          await tester.tap(10, first);
          expect(harness.cursors, [0, 0, 0]);
          expect(harness.activations, 1);
        });
      },
    );

    test('keeps the cursored card on screen as the cursor moves', () async {
      harness = _Harness(_settled(steps: 40));
      await testNocterm('turn reveal', size: _size, (tester) async {
        await tester.pumpComponent(harness.view);
        await tester.pump();
        expect(screenText(tester), contains(TimelineRole.agent.label));
        expect(screenText(tester), isNot(contains('Searched s0 ')));

        harness.logic.input(const PlaceCursor(0));
        await harness.refresh(tester);
        expect(screenText(tester), contains('Searched s0 '));
        expect(screenText(tester), isNot(contains(TimelineRole.agent.label)));
      });
    });

    test('follows a running thread until the mouse leaves its end, and '
        'again once the cursor is put back', () async {
      harness = _Harness(_live(steps: 40));
      await testNocterm('turn follow', size: _size, (tester) async {
        await tester.pumpComponent(harness.view);
        await tester.pump();
        expect(harness.state.following, isTrue);
        expect(harness.controller.isAutoScrollEnabled, isTrue);
        expect(screenText(tester), contains('Searched s39'));

        await _wheel(tester, MouseButton.wheelUp);
        expect(harness.controller.isAutoScrollEnabled, isFalse);
        expect(harness.follows, isNotEmpty);
        expect(harness.follows, everyElement(isFalse));
        expect(harness.state.following, isFalse);
        final told = harness.follows.length;

        harness.logic.input(const PlaceCursor(10));
        await harness.refresh(tester);
        expect(harness.state.following, isFalse);
        expect(harness.controller.isAutoScrollEnabled, isFalse);

        harness.logic.input(const ResumeFollowing());
        await harness.refresh(tester);
        expect(harness.state.following, isTrue);
        expect(harness.controller.isAutoScrollEnabled, isTrue);
        expect(harness.follows.length, told);
      });
    });
  });
}
