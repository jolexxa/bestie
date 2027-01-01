import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _time = DateTime.utc(2025);

MessageEntry _entry(
  String id,
  List<TranscriptBlock> blocks, {
  Role role = Role.assistant,
}) => MessageEntry(
  id: id,
  timestamp: _time,
  responseId: 1,
  entry: TranscriptEntry(
    id: TranscriptEntryId.v7(),
    role: role,
    blocks: blocks,
  ),
);

TranscriptToolCallBlock _call() => TranscriptToolCallBlock(
  id: TranscriptBlockId.v7(),
  stat: BlockStat(startedAt: DateTime.utc(2026), endedAt: DateTime.utc(2026)),
  toolCall: const ToolCallDefault(id: 'call', name: 'search', arguments: {}),
);

TranscriptToolCallResponseBlock _response(ToolCallResponse response) =>
    TranscriptToolCallResponseBlock(
      id: TranscriptBlockId.v7(),
      response: response,
    );

/// The rows alone; the turns and runs have their own tests.
List<TimelineItem> _fold(
  Iterable<ConversationEntry> entries, {
  bool live = false,
  bool tailOpen = true,
}) => foldTimeline(entries, live: live, tailOpen: tailOpen).items;

void main() {
  test(
    'groups streaming rows and trailing activity with the committed prompt',
    () {
      final history = foldTimeline([_entry('prompt', [], role: Role.user)]);
      final activity = CompactionMarkerTimelineItem(
        id: 'active',
        timestamp: _time,
        summary: '',
        tokensBefore: 100,
        running: true,
      );
      final timeline = foldTimeline(
        [
          _entry('reply', [
            TranscriptParagraphBlock(
              id: TranscriptBlockId.v7(),
              text: 'answer',
            ),
          ]),
        ],
        prefix: history,
        trailing: [activity],
        live: true,
        tailOpen: false,
      );
      expect(timeline.items.first, same(history.items.single));
      expect(timeline.items.last, same(activity));
      expect(timeline.turns.single.promptIndex, 0);
      expect(timeline.live?.replyIndex, 1);
      expect(timeline.live?.stepIndices, [2]);
      expect(timeline.spans.last.running, isFalse);
      expect(history.live, isNull);
    },
  );

  test('splits reasoning, tool activity, and answer in prompt order', () {
    final items = _fold([
      _entry('assistant', [
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'think'),
        _call(),
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'answer'),
      ]),
      _entry('tool', [
        _response(
          const ToolCallSucceeded(
            callId: 'call',
            toolName: 'search',
            content: 'ok',
          ),
        ),
      ], role: Role.tool),
    ]);

    expect(items[0], isA<ReasoningStubTimelineItem>());
    expect((items[1] as ToolActivityTimelineItem).result?.modelText, 'ok');
    expect((items[2] as MessageTimelineItem).text, 'answer');
  });

  test('folds reasoning into the text it produced', () {
    final items = _fold([
      _entry('assistant', [
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'hmm '),
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'yes'),
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'answer'),
      ]),
    ]);

    final answer = items.single as MessageTimelineItem;
    expect(answer.id, 'assistant#answer-0');
    expect(answer.reasoning?.text, 'hmm yes');
    expect(answer.text, 'answer');
  });

  test('gives each answer the thought before it', () {
    final items = _fold([
      _entry('assistant', [
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'one'),
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'first'),
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'two'),
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'second'),
      ]),
    ]).cast<MessageTimelineItem>();

    expect(items.map((item) => item.reasoning?.text), ['one', 'two']);
    expect(items.map((item) => item.text), ['first', 'second']);
  });

  test('a live answer carries its thought while it streams', () {
    final items = _fold([
      _entry('assistant', [
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'hmm'),
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'so'),
      ]),
    ], live: true);

    final answer = items.single as MessageTimelineItem;
    expect(answer.running, isTrue);
    expect(answer.reasoning?.text, 'hmm');
  });

  test('blank reasoning before text leaves the answer without a thought', () {
    final items = _fold([
      _entry('assistant', [
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: '  '),
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'answer'),
      ]),
    ]);

    expect((items.single as MessageTimelineItem).reasoning, isNull);
  });

  test('stamps each call with when and how the model wrote it', () {
    // The turn's timestamp is when it began; a call's own stat says when
    // it was actually emitted, which is what a reader wants to see.
    TranscriptToolCallBlock callAt(String id, DateTime endedAt) =>
        TranscriptToolCallBlock(
          id: TranscriptBlockId.v7(),
          stat: BlockStat(
            startedAt: endedAt.subtract(const Duration(seconds: 1)),
            endedAt: endedAt,
            tokenCount: 12,
          ),
          toolCall: ToolCallDefault(
            id: id,
            name: 'search',
            arguments: const {},
          ),
        );
    final first = _time.add(const Duration(seconds: 5));
    final second = _time.add(const Duration(seconds: 9));

    final items = _fold([
      _entry('assistant', [callAt('one', first), callAt('two', second)]),
    ]).cast<ToolActivityTimelineItem>();

    expect(items.map((item) => item.timestamp), [first, second]);
    expect(items.map((item) => item.stat.tokenCount), [12, 12]);
    expect(
      items.first.stat.startedAt,
      first.subtract(const Duration(seconds: 1)),
    );
  });

  test('marks unresolved tool calls as running only for a live turn', () {
    final settled = _fold([
      _entry('assistant', [_call()]),
    ]);
    final live = _fold([
      _entry('assistant', [_call()]),
    ], live: true);

    expect((settled.single as ToolActivityTimelineItem).running, isFalse);
    expect((live.single as ToolActivityTimelineItem).running, isTrue);
  });

  test('settles a trailing reasoning run once the tail closes', () {
    final reasoning = [
      TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'hmm'),
    ];
    final open = _fold([_entry('assistant', reasoning)], live: true);
    final closed = _fold(
      [_entry('assistant', reasoning)],
      live: true,
      tailOpen: false,
    );

    expect((open.single as ReasoningStubTimelineItem).running, isTrue);
    expect((closed.single as ReasoningStubTimelineItem).running, isFalse);
  });

  test('settles a trailing answer once the tail closes', () {
    final answer = [
      TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'so'),
    ];
    final open = _fold([_entry('assistant', answer)], live: true);
    final closed = _fold(
      [_entry('assistant', answer)],
      live: true,
      tailOpen: false,
    );

    expect((open.single as MessageTimelineItem).running, isTrue);
    expect((closed.single as MessageTimelineItem).running, isFalse);
  });

  test('keeps unresolved tool calls running when the tail closes', () {
    final closed = _fold(
      [
        _entry('assistant', [_call()]),
      ],
      live: true,
      tailOpen: false,
    );

    expect((closed.single as ToolActivityTimelineItem).running, isTrue);
  });

  test('renders each delivered job report as its own timeline item', () {
    final items = _fold([
      JobReportEntry(
        id: 'reports',
        timestamp: _time,
        responseId: 2,
        reports: const [
          DeliveredJobReport(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'a',
            ),
            toolName: 'shell',
            succeeded: true,
            body: 'done',
          ),
        ],
      ),
    ]);

    expect(items.single, isA<JobReportTimelineItem>());
  });

  test('renders each delivered agent message as its own timeline item', () {
    const first = AgentMessage(
      from: 'a',
      name: AgentName('A'),
      body: TextBody('one'),
    );
    const second = AgentMessage(
      from: 'b',
      name: AgentName('B'),
      body: SettledBody(RunStopped()),
    );
    final items = _fold([
      _entry('answer', [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'hi'),
      ]),
      AgentMessageEntry(
        id: 'messages',
        timestamp: _time,
        responseId: 2,
        messages: const [first, second],
      ),
    ]);

    final messages = items.whereType<AgentMessageTimelineItem>().toList();
    expect(items.length, 3);
    expect(messages.map((item) => item.message), [first, second]);
    expect(messages.map((item) => item.id), [
      'messages#message-0',
      'messages#message-1',
    ]);
    expect(messages.map((item) => item.responseId), [2, 2]);
  });

  group('backgrounded jobs', () {
    JobRunningInBackgroundEntry backgrounded(String callId) =>
        JobRunningInBackgroundEntry(
          id: 'bg-$callId',
          timestamp: _time,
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

    JobReportEntry reporting(String callId) => JobReportEntry(
      id: 'reports-$callId',
      timestamp: _time,
      responseId: 2,
      reports: [
        DeliveredJobReport(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: callId,
          ),
          toolName: 'bash',
          succeeded: true,
          body: 'done',
        ),
      ],
    );

    BackgroundJobTimelineItem only(List<TimelineItem> items) =>
        items.whereType<BackgroundJobTimelineItem>().single;

    test('renders a backgrounded job as its own row', () {
      final item = only(_fold([backgrounded('a')]));

      expect(item.job.callId, 'a');
      expect(item.settled, isNull);
    });

    test('settles the row from the report that shares its call id', () {
      // The report comes after the job in the entry list, so pairing it needs
      // the whole list read before the walk.
      final item = only(_fold([backgrounded('a'), reporting('a')]));

      expect(item.settled?.body, 'done');
    });

    test('leaves a job unsettled when the report is for another call', () {
      final item = only(_fold([backgrounded('a'), reporting('b')]));

      expect(item.settled, isNull);
    });

    test('keeps the report row alongside the job it settles', () {
      final items = _fold([backgrounded('a'), reporting('a')]);

      expect(items.map((i) => i.runtimeType), [
        BackgroundJobTimelineItem,
        JobReportTimelineItem,
      ]);
    });

    TranscriptToolCallBlock call(String id) => TranscriptToolCallBlock(
      id: TranscriptBlockId.v7(),
      stat: BlockStat(
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
      ),
      toolCall: ToolCallDefault(id: id, name: 'bash', arguments: const {}),
    );

    MessageEntry answered(String callId) => _entry('tool-$callId', [
      _response(
        ToolCallInBackground(
          callId: callId,
          toolName: 'bash',
          content: 'started $callId',
        ),
      ),
    ], role: Role.tool);

    test('pairs every parallel call with its answer when jobs interleave', () {
      // The session files each job right after the entry answering its call,
      // so the second call's answer arrives after the first call's job.
      final items = _fold([
        _entry('assistant', [call('a'), call('b')]),
        answered('a'),
        backgrounded('a'),
        answered('b'),
        backgrounded('b'),
      ]);

      final tools = items.whereType<ToolActivityTimelineItem>().toList();
      expect(tools.map((t) => t.result?.modelText), [
        'started a',
        'started b',
      ]);
    });

    test('seats each job under the call that started it', () {
      final items = _fold([
        _entry('assistant', [call('a'), call('b')]),
        answered('a'),
        backgrounded('a'),
        answered('b'),
        backgrounded('b'),
        _entry('answer', [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'done'),
        ]),
      ]);

      expect(
        items.map(
          (i) => switch (i) {
            ToolActivityTimelineItem(:final toolCall) => 'tool ${toolCall.id}',
            BackgroundJobTimelineItem(:final job) => 'job ${job.callId}',
            MessageTimelineItem(:final text) => text,
            _ => i.runtimeType.toString(),
          },
        ),
        ['tool a', 'job a', 'tool b', 'job b', 'done'],
      );
    });

    test('trails a job no call in the turn claims', () {
      final items = _fold([
        _entry('assistant', [call('a')]),
        answered('a'),
        backgrounded('a'),
        backgrounded('stray'),
      ]);

      expect(
        items.whereType<BackgroundJobTimelineItem>().map((i) => i.job.callId),
        ['a', 'stray'],
      );
      expect(items.last, isA<BackgroundJobTimelineItem>());
    });
  });

  test('groups a turn around the message that opened it, joined ones '
      'included', () {
    final timeline = foldTimeline([
      _entry('opener', [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'go'),
      ], role: Role.user),
      _entry('assistant', [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'ok'),
      ]),
      _entry('joined', [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'also'),
      ], role: Role.user),
    ]);

    expect(timeline.items.map((item) => item.responseId), [1, 1, 1]);
    final turn = timeline.turns.single;
    expect(turn.promptIndex, 0);
    expect(turn.replyIndex, 1);
    expect(turn.stepIndices, [2]);
    expect(timeline.opensTurn(0), isTrue);
    expect(timeline.opensTurn(2), isFalse);
  });

  test('every row of a burst carries its turn', () {
    final timeline = foldTimeline([
      _entry('assistant', [
        TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'think'),
        _call(),
      ]),
    ]);

    expect(timeline.items.map((item) => item.responseId), [1, 1]);
  });

  test('a user message is its own row and closes the turn before it', () {
    final items = _fold([
      _entry('assistant', [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'hi'),
      ]),
      _entry('user', [
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'ask'),
      ], role: Role.user),
    ]);

    expect(items.map((item) => item.id), ['assistant#answer-0', 'user']);
    expect((items.last as MessageTimelineItem).role, Role.user);
  });

  test('a notice, a model change and a compaction each make a row', () {
    final items = _fold([
      NoticeEntry(id: 'n', timestamp: _time, text: 'Welcome'),
      ModelChangeEntry(
        id: 'm',
        timestamp: _time,
        modelId: 'org/model',
        displayName: 'Model',
        contextSize: 4096,
      ),
      CompactionEntry(
        id: 'c',
        timestamp: _time,
        summary: 'Earlier',
        tokensBefore: 10,
      ),
    ]);

    expect(items, [
      isA<NoticeTimelineItem>().having((row) => row.text, 'text', 'Welcome'),
      isA<ModelCardTimelineItem>()
          .having((row) => row.card.modelId, 'modelId', 'org/model')
          .having((row) => row.card.phase, 'phase', ModelCardPhase.ready),
      isA<CompactionMarkerTimelineItem>()
          .having((row) => row.summary, 'summary', 'Earlier')
          .having((row) => row.tokensBefore, 'tokensBefore', 10),
    ]);
  });

  test('keeps system transcript entries out of timeline rows', () {
    expect(
      _fold([
        _entry(
          'summary',
          [
            TranscriptParagraphBlock(
              id: TranscriptBlockId.v7(),
              text: 'memory',
            ),
          ],
          role: Role.system,
        ),
      ]),
      isEmpty,
    );
  });
}
