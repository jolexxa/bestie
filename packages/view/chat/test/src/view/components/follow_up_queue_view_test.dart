import 'package:agent_repository/agent_repository.dart';
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/components/follow_up_queue_view.dart';
import 'package:bestie_chat_view/src/view/components/tool_label.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';

class _MockAgentsUseCase extends Mock implements AgentsUseCase {
  _MockAgentsUseCase() {
    when(() => capabilitiesOf(any())).thenReturn(SessionCapabilities.observer);
    when(
      () => capabilitiesOf(primaryAgentSessionId),
    ).thenReturn(SessionCapabilities.primary);
    when(() => voiceChanges).thenAnswer((_) => const Stream.empty());
  }
}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSandboxUseCase extends Mock implements SandboxUseCase {}

/// A Regular screen, four rows tall for the queue.
const _regular = Size(60, 30);

/// A Short screen.
const _short = Size(60, 20);

/// Labels hang: the content starts past the bar and the label margin.
const _hanging = ChatColumn(contentLeft: 12, measure: 44, hanging: true);

/// Labels run in at the pane's edge.
const _runIn = ChatColumn(contentLeft: 2, measure: 56, hanging: false);

JobReportFollowUp _report(int number, {bool succeeded = true}) =>
    JobReportFollowUp(
      DeliveredJobReport(
        callId: 'c-$number',
        toolName: 'shell',
        succeeded: succeeded,
        body: 'done',
        outstanding: 0,
        labelTemplate: 'job $number ${succeeded ? 'finished' : 'failed'}',
      ),
    );

AgentMessageFollowUp _message(MessageBody body) => AgentMessageFollowUp(
  AgentMessage(from: 'call-1', name: const AgentName('RSRCH'), body: body),
);

BehaviorSubject<T> _seeded<T>(T value) {
  final subject = BehaviorSubject<T>.seeded(value);
  addTearDown(subject.close);
  return subject;
}

ChatLogic _logic(FollowUpQueueState followUps) {
  final useCase = _MockAgentsUseCase();
  final provider = _MockProviderUseCase();
  final tools = _MockToolsUseCase();
  final sandbox = _MockSandboxUseCase();
  when(
    () => sandbox.readiness,
  ).thenAnswer((_) => _seeded(const SandboxReady()));
  when(
    () => sandbox.pendingApproval,
  ).thenAnswer((_) => _seeded<ApprovalRequest?>(null));
  const idle = ConversationIdle(
    timeline: ConversationTimeline.empty,
    conversationPhase: ConversationPhase.idle,
  );
  when(() => useCase.conversationState).thenReturn(idle);
  when(() => useCase.conversationStateOf(any())).thenReturn(idle);
  when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
  when(
    () => useCase.viewedSessionStream,
  ).thenAnswer((_) => _seeded(primaryAgentSessionId));
  when(
    () => useCase.conversationStreamOf(any()),
  ).thenAnswer((_) => const Stream.empty());
  when(() => useCase.followUpsStateOf(any())).thenReturn(followUps);
  when(
    () => useCase.followUpsOf(any()),
  ).thenAnswer((_) => const Stream.empty());
  when(() => provider.status).thenReturn(const ProviderStatusUnconfigured());
  when(() => provider.statusStream).thenAnswer((_) => const Stream.empty());
  when(
    () => useCase.conversationStream,
  ).thenAnswer((_) => const Stream.empty());
  when(
    () => useCase.subagentSummariesStream,
  ).thenAnswer((_) => const Stream.empty());
  when(
    () => useCase.conversationReplacements,
  ).thenAnswer((_) => const Stream.empty());
  when(() => useCase.rewindRequests).thenAnswer((_) => const Stream.empty());
  when(() => useCase.reasoningMode).thenAnswer((_) => _seeded('auto'));
  when(() => useCase.debugView).thenAnswer((_) => _seeded(false));
  when(
    () => tools.backgroundJobs,
  ).thenAnswer(
    (_) => _seeded(const <AgentSessionId, List<JobRunningInBackground>>{}),
  );
  final logic = ChatLogic(
    useCase: useCase,
    providerUseCase: provider,
    toolsUseCase: tools,
    sandboxUseCase: sandbox,
  )..start();
  addTearDown(
    () => logic
      ..stop()
      ..dispose(),
  );
  return logic;
}

/// The queue at the top of a screen [size] big, with [rows] to draw in.
Future<void> _golden(
  String name, {
  required FollowUpQueueState queue,
  required Size size,
  ChatColumn column = _hanging,
  int? rows,
}) => testNocterm(name, size: size, (tester) async {
  final logic = _logic(queue);
  await pumpEventQueue();
  await tester.pumpComponent(
    SizeClassProvider(
      child: AppTheme(
        data: appThemeDefault,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: size.width,
              height: (rows ?? SizeClass.at(size).height.zoneRows).toDouble(),
              child: FollowUpQueueView(
                state: logic.value,
                column: column,
                rows: rows ?? SizeClass.at(size).height.zoneRows,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await expectGolden(tester, name);
});

void main() {
  group('FollowUpQueueRows', () {
    test('counts a row per follow-up and per draft line, up to two', () {
      const queue = FollowUpQueueState(
        waiting: [],
        drafts: [UserDraft('one\ntwo\nthree')],
      );
      expect(queue.draftRows, draftRowsMax);
      expect(
        const FollowUpQueueState(
          waiting: [],
          drafts: [UserDraft('one')],
        ).draftRows,
        1,
      );
      expect(FollowUpQueueState.empty.draftRows, 0);
      final full = FollowUpQueueState(
        waiting: [_report(1), _report(2), _report(3)],
        drafts: const [UserDraft('one\ntwo')],
      );
      expect(full.rowCount(HeightClass.regular), 5);
    });

    test('a Short screen shows the draft alone, or the follow-ups without '
        'one', () {
      final withDraft = FollowUpQueueState(
        waiting: [_report(1)],
        drafts: const [UserDraft('one')],
      );
      expect(withDraft.waitingShown(HeightClass.short), isEmpty);
      expect(withDraft.rowCount(HeightClass.short), 1);
      final waitingOnly = FollowUpQueueState(waiting: [_report(1)]);
      expect(waitingOnly.waitingShown(HeightClass.short), hasLength(1));
      expect(waitingOnly.rowCount(HeightClass.short), 1);
    });
  });

  group('FollowUpRow', () {
    test('a report reads as its job settled', () {
      expect(_report(1).badge.glyph, '✓');
      expect(_report(1, succeeded: false).badge.accent, DetailAccent.error);
      expect(_report(1).labelSpans, _report(1).report.labelSpans);
    });

    test('a message reads as who sent it and how their run ended', () {
      final settled = _message(const SettledBody(RunStopped()));
      expect(settled.badge.glyph, '⚠');
      expect(settled.labelSpans, settled.message.labelSpans);
      expect(_message(const TextBody('hi')).badge.glyph, '·');
      expect(
        _message(const TextBody('hi')).badge.accent,
        DetailAccent.muted,
      );
    });
  });

  group('clampDraft', () {
    test('keeps a draft that fits', () {
      expect(clampDraft('one\ntwo', rows: 2), ['one', 'two']);
    });

    test('marks the last shown line when lines are left out', () {
      expect(clampDraft('one\ntwo\nthree', rows: 2), ['one', 'two…']);
      expect(clampDraft('one\ntwo', rows: 1), ['one…']);
    });
  });

  group('FollowUpQueueView', () {
    test('one report rides the cap', () async {
      await _golden(
        'follow_up_queue_one_report',
        queue: FollowUpQueueState(waiting: [_report(1)]),
        size: _regular,
        rows: 1,
      );
    });

    test(
      'follow-ups stack over the draft, YOU hanging in the margin',
      () async {
        await _golden(
          'follow_up_queue_reports_and_draft',
          queue: FollowUpQueueState(
            waiting: [
              _report(1),
              _message(const SettledBody(RunFinished(tokens: 3))),
              _report(2, succeeded: false),
            ],
            drafts: const [UserDraft('and then\ncheck the tests')],
          ),
          size: _regular,
          rows: 5,
        );
      },
    );

    test('YOU runs in before the draft when labels do', () async {
      await _golden(
        'follow_up_queue_run_in',
        queue: FollowUpQueueState(
          waiting: [_report(1)],
          drafts: const [UserDraft('and then check the tests')],
        ),
        size: _regular,
        column: _runIn,
        rows: 2,
      );
    });

    test('a Short screen shows the draft alone', () async {
      await _golden(
        'follow_up_queue_short_draft',
        queue: FollowUpQueueState(
          waiting: [_report(1), _report(2)],
          drafts: const [UserDraft('and then check the tests')],
        ),
        size: _short,
        rows: 1,
      );
    });

    test('follow-ups scroll to the newest once they overflow the rows above '
        'the draft', () async {
      await _golden(
        'follow_up_queue_overflow',
        queue: FollowUpQueueState(
          waiting: [
            for (var number = 1; number <= 5; number++) _report(number),
          ],
          drafts: const [UserDraft('and then check the tests')],
        ),
        size: _regular,
      );
    });

    test('a long draft is cut to two rows, each cut to its width', () async {
      await _golden(
        'follow_up_queue_long_draft',
        queue: const FollowUpQueueState(
          waiting: [],
          drafts: [
            UserDraft(
              'first line runs on and on, well past the edge of the room '
              'it has\nsecond line\nthird line never shows',
            ),
          ],
        ),
        size: _regular,
        rows: 2,
      );
    });

    test('draws nothing with no rows or nothing queued', () async {
      await testNocterm('follow_up_queue_empty', size: _regular, (
        tester,
      ) async {
        final logic = _logic(FollowUpQueueState.empty);
        await tester.pumpComponent(
          SizeClassProvider(
            child: AppTheme(
              data: appThemeDefault,
              child: TuiTheme(
                data: appThemeDefault.tui,
                child: FollowUpQueueView(
                  state: logic.value,
                  column: _hanging,
                  rows: 4,
                ),
              ),
            ),
          ),
        );

        expect(screenText(tester).trim(), isEmpty);
      });
    });
  });
}
