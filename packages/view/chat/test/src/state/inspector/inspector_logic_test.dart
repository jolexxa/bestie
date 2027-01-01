import 'package:bestie_chat_view/src/state/inspector/inspector.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _when = DateTime.utc(2026);

MessageTimelineItem _message(String id, Role role, {int? turn}) =>
    MessageTimelineItem(
      id: id,
      role: role,
      timestamp: _when,
      responseId: turn,
      blocks: [TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: id)],
    );

MessageTimelineItem _prompt(String id, {required int turn}) =>
    _message(id, Role.user, turn: turn);

MessageTimelineItem _reply(String id, {required int turn}) =>
    _message(id, Role.assistant, turn: turn);

ToolActivityTimelineItem _tool(
  String id, {
  required int turn,
  bool running = false,
}) => ToolActivityTimelineItem(
  id: id,
  timestamp: _when,
  stat: BlockStat(startedAt: _when, endedAt: _when),
  toolCall: const ToolCallDefault(id: 'tc', name: 'shell', arguments: {}),
  responseId: turn,
  running: running,
);

JobReportTimelineItem _report(String id, {required int turn}) =>
    JobReportTimelineItem(
      id: id,
      timestamp: _when,
      responseId: turn,
      report: const DeliveredJobReport(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: 'c',
        ),
        toolName: 'bash',
        succeeded: true,
        body: 'done',
      ),
    );

BackgroundJobTimelineItem _backgroundJob(String id, {required String callId}) =>
    BackgroundJobTimelineItem(
      id: id,
      timestamp: _when,
      responseId: 2,
      job: JobRunningInBackground(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'agent',
          responseId: 'r',
          callId: callId,
        ),
        toolName: 'bash',
      ),
    );

/// A settled exchange with two jobs still running behind it.
ConversationTimeline _withJobs() => _timeline([
  ..._settled().items,
  _backgroundJob('j1', callId: 'call-1'),
  _backgroundJob('j2', callId: 'call-2'),
]);

ModelCardTimelineItem _card(String id) => ModelCardTimelineItem(
  id: id,
  timestamp: _when,
  card: const ModelSnapshot(
    modelId: 'm',
    displayName: 'M',
    contextSize: 1,
    provider: 'p',
    phase: ModelCardPhase.ready,
  ),
);

ConversationTimeline _timeline(List<TimelineItem> items) =>
    ConversationTimeline.of(items);

/// One settled exchange: prompt, two steps, reply.
ConversationTimeline _settled() => _timeline([
  _prompt('p1', turn: 1),
  _tool('s1', turn: 1),
  _tool('s2', turn: 1),
  _reply('r1', turn: 1),
]);

/// A settled exchange, then a prompt still being answered.
ConversationTimeline _withLive() => _timeline([
  _prompt('p1', turn: 1),
  _reply('r1', turn: 1),
  _prompt('p2', turn: 2),
  _tool('s2', turn: 2, running: true),
]);

/// Each card as `kind:row`, so a thread reads as one line.
List<String> _describe(List<ThreadCard> cards) => [
  for (final card in cards)
    switch (card) {
      PromptExcerptCard() => 'prompt:${card.itemIndex}',
      StepCard() => 'step:${card.itemIndex}',
      ReplyExcerptCard() => 'reply:${card.itemIndex}',
    },
];

void main() {
  late InspectorLogic logic;

  setUp(() {
    logic = InspectorLogic()..start();
  });

  tearDown(() {
    logic.dispose();
  });

  group('cardsOf', () {
    test('the prompt face is the prompt then the steps', () {
      final turn = _settled().turns.single;
      expect(_describe(cardsOf(turn, TurnFace.prompt)), [
        'prompt:0',
        'step:1',
        'step:2',
      ]);
    });

    test('the response face is the steps then the reply', () {
      final turn = _settled().turns.single;
      expect(_describe(cardsOf(turn, TurnFace.response)), [
        'step:1',
        'step:2',
        'reply:3',
      ]);
    });

    test('a face with nothing shows the other', () {
      final replyOnly = _timeline([_reply('r1', turn: 1)]).turns.single;
      final promptOnly = _timeline([_prompt('p1', turn: 1)]).turns.single;

      expect(_describe(cardsOf(replyOnly, TurnFace.prompt)), ['reply:0']);
      expect(_describe(cardsOf(promptOnly, TurnFace.response)), ['prompt:0']);
    });
  });

  group('EmptyState', () {
    test('is where the inspector starts, with nothing to read', () {
      final state = logic.value;
      expect(state, isA<EmptyState>());
      expect(state.canClimb, isFalse);
      expect(state.propertiesSource, isNull);
      expect(state.subjectItem, isNull);
      expect(state.isOpenedBy(0), isFalse);
      expect(state.offersLiveJump, isFalse);
    });

    test('an empty timeline leaves it empty', () {
      logic.input(const TimelineReshaped(ConversationTimeline.empty));
      expect(logic.value, isA<EmptyState>());
    });

    test('the first rows open the tail', () {
      logic.input(TimelineReshaped(_settled()));

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.response);
      expect(state.cursor, 2);
    });

    test('rows before any turn are read on their own', () {
      logic.input(TimelineReshaped(_timeline([_card('seed'), _card('two')])));

      final state = logic.value as ItemFromTimelineState;
      expect(state.itemIndex, 1);
      expect(state.canClimb, isFalse);
    });

    test('a last turn without a reply opens from the prompt', () {
      logic.input(TimelineReshaped(_withLive()));

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.prompt);
      expect(state.turn.responseId, 2);
    });
  });

  group('ShowSelection', () {
    setUp(() {
      logic.input(TimelineReshaped(_settled()));
    });

    test('a prompt opens its turn from the prompt face', () {
      logic.input(const ShowSelection(0));

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.prompt);
      expect(_describe(state.cards), ['prompt:0', 'step:1', 'step:2']);
      expect(state.cursor, 0);
      expect(state.subjectItem.id, 'p1');
      expect(state.propertiesSource, isNull);
      expect(state.isOpenedBy(0), isTrue);
      expect(state.isOpenedBy(3), isFalse);
    });

    test('a reply opens its turn from the response face', () {
      logic.input(const ShowSelection(3));

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.response);
      expect(_describe(state.cards), ['step:1', 'step:2', 'reply:3']);
      expect(state.cursor, 2);
      expect(state.subjectItem.id, 'r1');
      expect(state.isOpenedBy(3), isTrue);
      expect(state.isOpenedBy(0), isFalse);
    });

    test('a step is read on its own', () {
      logic.input(const ShowSelection(1));

      final state = logic.value as ItemFromTimelineState;
      expect(state.item.id, 's1');
      expect(state.canClimb, isFalse);
      expect(state.propertiesSource.id, 's1');
      expect(state.subjectItem.id, 's1');
      expect(state.isOpenedBy(1), isTrue);
      expect(state.isOpenedBy(0), isFalse);
    });

    test('an earlier answer in a turn is read on its own', () {
      logic
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p1', turn: 1),
              _reply('thought', turn: 1),
              _tool('s1', turn: 1),
              _reply('r1', turn: 1),
            ]),
          ),
        )
        ..input(const ShowSelection(1));

      expect((logic.value as ItemFromTimelineState).item.id, 'thought');
    });

    test('a follow-up joined to a turn is read on its own', () {
      logic
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p1', turn: 1),
              _tool('s1', turn: 1),
              _prompt('joined', turn: 1),
              _reply('r1', turn: 1),
            ]),
          ),
        )
        ..input(const ShowSelection(2));

      expect((logic.value as ItemFromTimelineState).item.id, 'joined');
    });

    test('a system message is read on its own', () {
      logic
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p1', turn: 1),
              _message('sys', Role.system, turn: 1),
            ]),
          ),
        )
        ..input(const ShowSelection(1));

      expect(logic.value, isA<ItemFromTimelineState>());
    });

    test('a row off the end changes nothing', () {
      logic
        ..input(const ShowSelection(1))
        ..input(const ShowSelection(9))
        ..input(const ShowSelection(-1));

      expect((logic.value as ItemFromTimelineState).item.id, 's1');
    });

    test('a running turn opens with the cursor on its last card', () {
      logic
        ..input(TimelineReshaped(_withLive()))
        ..input(const ShowSelection(2));

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.prompt);
      expect(state.cursor, 1);
      expect(state.following, isTrue);
    });

    test('the last row of a running turn follows that turn', () {
      logic
        ..input(TimelineReshaped(_withLive()))
        ..input(const ShowSelection(3));

      final state = logic.value as TurnViewState;
      expect(state.turn.responseId, 2);
      expect(state.face, TurnFace.prompt);
      expect(state.following, isTrue);
      expect(state.isOpenedBy(3), isTrue);

      logic.input(const PlaceCursor(0));
      expect(state.isOpenedBy(3), isFalse);
    });

    test('an earlier step of a running turn is read on its own', () {
      logic
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p1', turn: 1),
              _tool('s1', turn: 1),
              _tool('s2', turn: 1, running: true),
            ]),
          ),
        )
        ..input(const ShowSelection(1));

      expect((logic.value as ItemFromTimelineState).item.id, 's1');
    });
  });

  group('TurnViewState cursor', () {
    setUp(() {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(0));
    });

    TurnViewState state() => logic.value as TurnViewState;

    test('moves and clamps to the cards', () {
      logic.input(const MoveCursor(1));
      expect(state().cursor, 1);

      logic.input(const MoveCursor(5));
      expect(state().cursor, 2);

      logic.input(const MoveCursor(-9));
      expect(state().cursor, 0);
    });

    test('is placed on a card', () {
      logic.input(const PlaceCursor(1));
      expect(state().cursor, 1);
    });

    test('never follows a settled turn', () {
      logic.input(const ResumeFollowing());
      expect(state().cursor, 2);
      expect(state().following, isFalse);
    });

    test('activating an excerpt asks the chat to jump there', () {
      final jumps = <int>[];
      final binding = logic.bind()
        ..onOutput<JumpRequested>((output) => jumps.add(output.itemIndex));

      logic
        ..input(const Activate())
        ..input(const ShowSelection(3))
        ..input(const Activate());

      expect(jumps, [0, 3]);
      expect(logic.value, isA<TurnViewState>());
      binding.dispose();
    });
  });

  group('following', () {
    setUp(() {
      logic.input(TimelineReshaped(_withLive()));
    });

    TurnViewState state() => logic.value as TurnViewState;

    test('rides the last card of a live turn until the cursor leaves', () {
      expect(state().following, isTrue);

      logic.input(const MoveCursor(-1));
      expect(state().following, isFalse);

      logic.input(const ResumeFollowing());
      expect(state().following, isTrue);
    });

    test('a cursor on the last card stays last as the turn grows', () {
      logic.input(
        TimelineReshaped(
          _timeline([
            _prompt('p1', turn: 1),
            _reply('r1', turn: 1),
            _prompt('p2', turn: 2),
            _tool('s2', turn: 2),
            _tool('s3', turn: 2, running: true),
          ]),
        ),
      );

      expect(state().cursor, 2);
      expect(state().following, isTrue);
    });

    test('a cursor elsewhere holds its place as the turn grows', () {
      logic
        ..input(const PlaceCursor(0))
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p1', turn: 1),
              _reply('r1', turn: 1),
              _prompt('p2', turn: 2),
              _tool('s2', turn: 2),
              _tool('s3', turn: 2, running: true),
            ]),
          ),
        );

      expect(state().cursor, 0);
    });

    test('a cursor past a shrunken thread clamps', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(0))
        ..input(const PlaceCursor(1))
        ..input(
          TimelineReshaped(
            _timeline([_prompt('p1', turn: 1), _reply('r1', turn: 1)]),
          ),
        );

      expect(state().cursor, 0);
    });
  });

  group('the live turn', () {
    setUp(() {
      logic
        ..input(TimelineReshaped(_withLive()))
        ..input(const ShowSelection(0));
    });

    test('is offered while another turn shows', () {
      expect(logic.value.offersLiveJump, isTrue);
      expect(logic.value.showsTurn(_withLive().live!), isFalse);
    });

    test('GoLive opens it from the prompt with the cursor last', () {
      logic.input(const GoLive());

      final state = logic.value as TurnViewState;
      expect(state.turn.responseId, 2);
      expect(state.face, TurnFace.prompt);
      expect(state.cursor, 1);
      expect(state.offersLiveJump, isFalse);
    });

    test('is offered from a step of its own', () {
      logic
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p2', turn: 2),
              _tool('s1', turn: 2),
              _tool('s2', turn: 2, running: true),
            ]),
          ),
        )
        ..input(const ShowSelection(1));

      expect(logic.value, isA<ItemFromTimelineState>());
      expect(logic.value.offersLiveJump, isTrue);
    });

    test('GoLive with nothing in flight changes nothing', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(1))
        ..input(const GoLive());

      expect(logic.value, isA<ItemFromTimelineState>());
      expect(logic.value.offersLiveJump, isFalse);
    });
  });

  group('ShowSubmittedTurn', () {
    test('opens the last turn from the prompt', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(3))
        ..input(
          TimelineReshaped(
            _timeline([..._settled().items, _prompt('p2', turn: 2)]),
          ),
        )
        ..input(const ShowSubmittedTurn());

      final state = logic.value as TurnViewState;
      expect(state.turn.responseId, 2);
      expect(state.face, TurnFace.prompt);
      expect(state.cursor, 0);
    });

    test('with no turn changes nothing', () {
      logic
        ..input(TimelineReshaped(_timeline([_card('seed')])))
        ..input(const ShowSubmittedTurn());

      expect(logic.value, isA<ItemFromTimelineState>());
    });

    test('a turn without a prompt shows its response face', () {
      logic
        ..input(TimelineReshaped(_timeline([_reply('r1', turn: 1)])))
        ..input(const ShowSelection(0))
        ..input(const ShowSubmittedTurn());

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.response);
      expect(state.cursor, 0);
    });
  });

  group('a turn that opens after the last', () {
    ConversationTimeline queued() => _timeline([
      ..._settled().items,
      _prompt('p2', turn: 2),
      _tool('s3', turn: 2, running: true),
    ]);

    test('takes over a view of the last turn, from any card', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(0))
        ..input(const PlaceCursor(1))
        ..input(TimelineReshaped(queued()));

      final state = logic.value as TurnViewState;
      expect(state.turn.responseId, 2);
      expect(state.face, TurnFace.prompt);
      expect(state.following, isTrue);
    });

    test('leaves a view of an older turn be', () {
      logic
        ..input(TimelineReshaped(_withLive()))
        ..input(const ShowSelection(0))
        ..input(
          TimelineReshaped(
            _timeline([
              ..._withLive().items,
              _prompt('p3', turn: 3),
            ]),
          ),
        );

      expect((logic.value as TurnViewState).turn.responseId, 1);
    });

    test('leaves a step drilled from the last turn be', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(0))
        ..input(const PlaceCursor(1))
        ..input(const Activate())
        ..input(TimelineReshaped(queued()));

      expect(logic.value, isA<DrilledItemState>());
    });
  });

  group('the subject of a face without its message', () {
    test("is the last card's row", () {
      logic.input(
        TimelineReshaped(
          _timeline([
            _report('job', turn: 2),
            _tool('s1', turn: 2, running: true),
          ]),
        ),
      );

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.prompt);
      expect(state.subjectItem.id, 's1');
      expect(state.isOpenedBy(0), isFalse);
    });

    test('follows the thread when the reply goes', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(3))
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p1', turn: 1),
              _tool('s1', turn: 1),
              _tool('s2', turn: 1),
            ]),
          ),
        );

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.response);
      expect(state.subjectItem.id, 's2');
    });
  });

  group('reshaping a turn view', () {
    test('re-anchors the turn where it moved', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(0))
        ..input(
          TimelineReshaped(_timeline([_card('seed'), ..._settled().items])),
        );

      final state = logic.value as TurnViewState;
      expect(state.turn.responseId, 1);
      expect(state.subjectItem.id, 'p1');
    });

    test('a turn gone leaves for the tail', () {
      logic
        ..input(TimelineReshaped(_withLive()))
        ..input(const ShowSelection(0))
        ..input(
          TimelineReshaped(
            _timeline([_prompt('p2', turn: 2), _reply('r2', turn: 2)]),
          ),
        );

      final state = logic.value as TurnViewState;
      expect(state.turn.responseId, 2);
      expect(state.face, TurnFace.response);
    });

    test('everything gone leaves it empty', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const TimelineReshaped(ConversationTimeline.empty));

      expect(logic.value, isA<EmptyState>());
    });
  });

  group('reshaping an item from the timeline', () {
    test('re-anchors the row where it moved', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(1))
        ..input(
          TimelineReshaped(_timeline([_card('seed'), ..._settled().items])),
        );

      final state = logic.value as ItemFromTimelineState;
      expect(state.itemIndex, 2);
      expect(state.item.id, 's1');
    });

    test('a row gone leaves for the tail', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(1))
        ..input(
          TimelineReshaped(
            _timeline([_prompt('p1', turn: 1), _reply('r1', turn: 1)]),
          ),
        );

      expect(logic.value, isA<TurnViewState>());
    });
  });

  group('drilling into a step', () {
    setUp(() {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(0))
        ..input(const PlaceCursor(2))
        ..input(const Activate());
    });

    test('reads the step with a way back', () {
      final state = logic.value as DrilledItemState;
      expect(state.item.id, 's2');
      expect(state.canClimb, isTrue);
      expect(state.propertiesSource.id, 's2');
      expect(state.isOpenedBy(2), isTrue);
    });

    test('is what the row that opened its thread opens', () {
      final state = logic.value as DrilledItemState;
      expect(state.isOpenedBy(0), isTrue);
      expect(state.isOpenedBy(1), isFalse);
      expect(state.isOpenedBy(3), isFalse);
    });

    test('Back climbs to the thread with the cursor on the step', () {
      logic
        ..input(const Back())
        ..input(const MoveCursor(0));

      final state = logic.value as TurnViewState;
      expect(state.face, TurnFace.prompt);
      expect(state.cursor, 2);
    });

    test('keeps the thread it climbs back to, cursor and all', () {
      final state = logic.value as DrilledItemState;
      expect(state.face, TurnFace.prompt);
      expect(state.cursor, 2);
      expect(state.turn.promptIndex, 0);
      expect(state.following, isFalse);
    });

    test('the cursor and the activate key do nothing while drilled', () {
      logic
        ..input(const MoveCursor(-1))
        ..input(const Activate());

      expect(logic.value, isA<DrilledItemState>());
      expect((logic.value as DrilledItemState).cursor, 2);
    });

    test('the step re-anchors where it moved', () {
      logic.input(
        TimelineReshaped(_timeline([_card('seed'), ..._settled().items])),
      );

      final state = logic.value as DrilledItemState;
      expect(state.itemIndex, 3);
      expect(state.item.id, 's2');

      logic.input(const Back());
      expect((logic.value as TurnViewState).cursor, 2);
    });

    test('the step gone leaves for the tail', () {
      logic.input(
        TimelineReshaped(
          _timeline([_prompt('p1', turn: 1), _reply('r1', turn: 1)]),
        ),
      );

      expect(logic.value, isA<TurnViewState>());
    });

    test('the thread gone leaves the step on its own', () {
      logic.input(
        TimelineReshaped(_timeline([_card('seed'), _tool('s2', turn: 2)])),
      );

      final state = logic.value as ItemFromTimelineState;
      expect(state.item.id, 's2');
      expect(state.canClimb, isFalse);
    });

    test('a step no longer of its thread climbs to the end', () {
      logic
        ..input(
          TimelineReshaped(
            _timeline([
              _prompt('p1', turn: 1),
              _prompt('p2', turn: 2),
              _tool('s2', turn: 2),
            ]),
          ),
        )
        ..input(const Back());

      final state = logic.value as TurnViewState;
      expect(state.turn.responseId, 1);
      expect(state.cursor, 0);
    });
  });

  group('ShowJob', () {
    test("shows the job's row, which a click on that row opens", () {
      logic
        ..input(TimelineReshaped(_withJobs()))
        ..input(const ShowJob('call-2'));

      final state = logic.value as JobSubjectState;
      expect(state.item.id, 'j2');
      expect(state.propertiesSource.id, 'j2');
      expect(state.showsJob('call-2'), isTrue);
      expect(state.showsJob('call-1'), isFalse);
      expect(state.isOpenedBy(5), isTrue);
      expect(state.canClimb, isFalse);
    });

    test('moves between jobs', () {
      logic
        ..input(TimelineReshaped(_withJobs()))
        ..input(const ShowJob('call-2'))
        ..input(const ShowJob('call-1'));

      expect((logic.value as JobSubjectState).item.id, 'j1');
    });

    test('stays put for a job the timeline has no row of', () {
      logic
        ..input(TimelineReshaped(_withJobs()))
        ..input(const ShowSelection(1))
        ..input(const ShowJob('elsewhere'));

      expect(logic.value, isA<ItemFromTimelineState>());
      expect(logic.value.showsJob('elsewhere'), isFalse);
    });

    test('keeps its job as the rows move', () {
      logic
        ..input(TimelineReshaped(_withJobs()))
        ..input(const ShowJob('call-1'))
        ..input(
          TimelineReshaped(_timeline([_card('seed'), ..._withJobs().items])),
        );

      final state = logic.value as JobSubjectState;
      expect(state.itemIndex, 5);
      expect(state.item.id, 'j1');
    });

    test('leaves for the tail when its row is gone', () {
      logic
        ..input(TimelineReshaped(_withJobs()))
        ..input(const ShowJob('call-1'))
        ..input(TimelineReshaped(_settled()));

      expect(logic.value, isA<TurnViewState>());
    });

    test('gives way to a selection', () {
      logic
        ..input(TimelineReshaped(_withJobs()))
        ..input(const ShowJob('call-1'))
        ..input(const ShowSelection(1));

      expect(logic.value, isA<ItemFromTimelineState>());
    });
  });

  group('ResetInspector', () {
    test('forgets everything', () {
      logic
        ..input(TimelineReshaped(_settled()))
        ..input(const ShowSelection(1))
        ..input(const ResetInspector());

      expect(logic.value, isA<EmptyState>());
      expect(logic.value.timeline.isEmpty, isTrue);
    });

    test('forgets the job it showed', () {
      logic
        ..input(TimelineReshaped(_withJobs()))
        ..input(const ShowJob('call-1'))
        ..input(const ResetInspector());

      expect(logic.value, isA<EmptyState>());
      expect(logic.get<InspectorData>().jobCallId, isNull);
    });
  });
}
