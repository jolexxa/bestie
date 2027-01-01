import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show TranscriptBlockLexer, composeCompactionMemoryText;
import 'package:bestie_chat_view/src/view/details/activity_badge.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/details/item_details_mapping.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _t0 = DateTime.utc(2026, 1, 1, 14, 30);

ToolActivityTimelineItem _tool({
  String name = 'calculator',
  Map<String, Object?> arguments = const {'expression': '2+2'},
  ToolCallResponse? result,
  BlockStat? stat,
  bool running = false,
}) => ToolActivityTimelineItem(
  id: 't1',
  timestamp: _t0,
  stat: stat ?? BlockStat(startedAt: _t0, endedAt: _t0),
  toolCall: ToolCallDefault(id: 'tc1', name: name, arguments: arguments),
  result: result,
  running: running,
);

/// A shell call that ended with [status], as the strip reads it.
List<String> _exitDisplays(ExitStatus status) => [
  for (final measurement in _tool(
    result: ToolCallFailed(
      callId: 'tc1',
      toolName: 'bash',
      message: 'ended',
      contribution: ExitContribution(status: status),
    ),
  ).details.measurements)
    measurement.displayAt(_t0),
];

/// One line added to the file at [path], as the worker reports it.
DiffContribution _change(String path) =>
    DiffContribution(path: path, lines: 5, chars: 48, added: 1, removed: 0);

/// The sections of type [T] across both tabs.
List<T> _sections<T extends DetailSection>(ItemDetails details) => [
  for (final section in [...details.properties, ...details.content])
    if (section is T) section,
];

void main() {
  group('every item gets the same spine', () {
    // Whatever the row is, the pane draws a title and one dim meta line in
    // the same place. A new kind of row inherits the layout rather than
    // inventing one, which is the whole point of mapping before rendering.
    final items = <String, TimelineItem>{
      'message': MessageTimelineItem(
        id: 'm1',
        role: Role.assistant,
        timestamp: _t0,
        blocks: const [],
      ),
      'reasoning': ReasoningStubTimelineItem(
        id: 'r1',
        timestamp: _t0,
        text: 'thinking',
      ),
      'tool': _tool(),
      'tool call draft': ToolCallDraftTimelineItem(id: 'd1', timestamp: _t0),
      'background job': BackgroundJobTimelineItem(
        id: 'j1',
        timestamp: _t0,
        job: const JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'tc1',
          ),
          toolName: 'bash',
        ),
      ),
      'job report': JobReportTimelineItem(
        id: 's1',
        timestamp: _t0,
        report: const DeliveredJobReport(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'c1',
          ),
          toolName: 'Research',
          succeeded: true,
          body: 'findings',
        ),
      ),
      'agent message': AgentMessageTimelineItem(
        id: 'am1',
        timestamp: _t0,
        message: const AgentMessage(
          from: 'call-1',
          name: AgentName('RSRCH'),
          body: TextBody('hi'),
        ),
      ),
      'compaction': CompactionMarkerTimelineItem(
        id: 'c1',
        timestamp: _t0,
        summary: 'note',
        tokensBefore: 1234,
      ),
      'notice': NoticeTimelineItem(id: 'n1', timestamp: _t0, text: 'welcome'),
      'model card': ModelCardTimelineItem(
        id: 'mc1',
        timestamp: _t0,
        card: const ModelSnapshot.remote(
          modelId: 'org/model',
          displayName: 'Model',
          contextSize: 4096,
          provider: 'OpenRouter',
        ),
      ),
    };

    for (final MapEntry(key: name, value: item) in items.entries) {
      test('$name is named and ends its facts with the time', () {
        final details = item.details;
        expect(
          details.title.isNotEmpty || details.pill != null,
          isTrue,
          reason: '$name needs a title or a pill that names it',
        );
        expect(
          details.measurements.last.displayAt(_t0),
          'at 2:30 PM',
          reason: '$name needs a time',
        );
      });
    }
  });

  group('a tool call still being drafted', () {
    final details = ToolCallDraftTimelineItem(
      id: 'd1',
      timestamp: _t0,
    ).details;

    test('reads as a running row with nothing to show yet', () {
      expect(details.title, 'Tool call');
      expect(details.accent, DetailAccent.running);
      expect(details.pill, isA<RunningPill>());
      expect(details.content, isEmpty);
      expect(details.properties, isEmpty);
    });
  });

  group('the measurement strip holds its shape', () {
    ReasoningStubTimelineItem streaming({int? tokens, Duration? took}) =>
        ReasoningStubTimelineItem(
          id: 'r1',
          timestamp: _t0,
          text: 'thinking',
          running: tokens == null,
          stat: BlockStat(
            startedAt: _t0,
            endedAt: _t0.add(took ?? Duration.zero),
            tokenCount: tokens,
          ),
        );

    // The reading that arrives last used to arrive as a whole new segment,
    // so the line grew under the reader mid-stream.
    test('declares every slot before any of them has a number', () {
      final live = streaming();
      final settled = streaming(tokens: 51, took: const Duration(seconds: 2));

      expect(
        live.details.measurements.length,
        settled.details.measurements.length,
      );
    });

    test('draws an empty slot rather than omitting it', () {
      final displays = [
        for (final m in streaming().details.measurements) m.displayAt(_t0),
      ];
      expect(displays, contains('— tok'));
      expect(displays, contains('— tok/s'));
    });

    test('fills the slot in once the run settles', () {
      final displays = [
        for (final m in streaming(
          tokens: 100,
          took: const Duration(seconds: 2),
        ).details.measurements)
          m.displayAt(_t0),
      ];
      expect(displays, contains('100 tok'));
      expect(displays, contains('50.0 tok/s'));
    });

    test('reads the same rate once a settled answer is split into lines', () {
      final answer = TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: Role.assistant,
        blocks: [
          TranscriptParagraphBlock(
            id: TranscriptBlockId.v7(),
            text: 'one\ntwo\nthree\nfour\n',
            stat: BlockStat(
              startedAt: _t0,
              endedAt: _t0.add(const Duration(seconds: 2)),
              tokenCount: 100,
            ),
          ),
        ],
      );
      final lexed = const TranscriptBlockLexer().lexEntry(answer);
      final displays = [
        for (final m in MessageTimelineItem(
          id: 'm1',
          role: Role.assistant,
          timestamp: _t0,
          blocks: lexed.blocks,
        ).details.measurements)
          m.displayAt(_t0),
      ];

      expect(lexed.blocks, hasLength(4));
      expect(displays, contains('100 tok'));
      expect(displays, contains('50.0 tok/s'));
    });

    // A tool call in flight has no elapsed time yet either.
    test('holds a slot for a call that has not landed', () {
      expect(
        _tool().details.measurements.map((m) => m.displayAt(_t0)),
        contains('—'),
      );
    });

    // The delta clock stops between chunks; a live slot keeps counting from
    // when the run began so the reading moves with the wall clock.
    test('counts up from when a live run began', () {
      final details = streaming().details;
      final later = _t0.add(const Duration(milliseconds: 2500));

      expect(details.live, isTrue);
      expect(
        details.measurements.map((m) => m.displayAt(later)),
        contains('2s'),
      );
    });

    test('settles on how long the run took once it lands', () {
      final details = streaming(
        tokens: 100,
        took: const Duration(seconds: 2),
      ).details;
      final muchLater = _t0.add(const Duration(minutes: 5));

      expect(details.live, isFalse);
      expect(
        details.measurements.map((m) => m.displayAt(muchLater)),
        contains('2.0s'),
      );
    });

    test('a streaming message counts from its first block', () {
      final details = MessageTimelineItem(
        id: 'm1',
        role: Role.assistant,
        timestamp: _t0,
        running: true,
        blocks: [
          TranscriptParagraphBlock(
            id: TranscriptBlockId.v7(),
            text: 'hel',
            stat: BlockStat(
              startedAt: _t0,
              endedAt: _t0.add(const Duration(milliseconds: 300)),
            ),
          ),
        ],
      ).details;

      expect(details.live, isTrue);
      expect(
        details.measurements.map(
          (m) => m.displayAt(_t0.add(const Duration(seconds: 4))),
        ),
        contains('4s'),
      );
    });
  });

  group('inputs and outputs split across tabs', () {
    // The command that produced the output is already on the stub that was
    // clicked to get here; Details is what the pane was opened for, and the
    // arguments sit behind the `{}` tab.
    test('a shell call offers its terminal over its text', () {
      final details = _tool(
        name: 'bash',
        result: const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'bash',
          content: '4',
          contribution: ExitContribution(status: ExitedWithCode(0)),
        ),
      ).details;

      expect(details.shellCallId, 'tc1');
      expect(details.content.single, isA<TextSection>());
      expect(details.properties.single, isA<FactsSection>());
    });

    // Only a shell has a terminal to show; any other tool mounting one would
    // be a terminal with nothing on it, over the text it does have.
    test('any other tool shows its text and no terminal', () {
      final details = _tool(result: _succeeded('4')).details;

      expect(details.shellCallId, isNull);
      expect((details.content.first as TextSection).text, '4');
    });

    test('a background job puts its shell in Details', () {
      final details = BackgroundJobTimelineItem(
        id: 'j1',
        timestamp: _t0,
        job: const JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'tc1',
          ),
          toolName: 'bash',
        ),
        settled: const DeliveredJobReport(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'tc1',
          ),
          toolName: 'bash',
          succeeded: true,
          body: 'output',
        ),
      ).details;

      // The shell is the whole of it: the report reads better as the terminal
      // that produced it, and stands in only when there is no terminal.
      expect(details.shellCallId, 'tc1');
      expect((details.content.single as TextSection).label, 'Report');
    });

    // A job is titled by its tool, so a backgrounded shell reads as
    // `bash` and nothing else. What it was asked to run is the only
    // thing telling one apart from another, so it is carried even though it
    // comes second.
    test('a background job still says what it was asked to run', () {
      final details = BackgroundJobTimelineItem(
        id: 'j1',
        timestamp: _t0,
        job: const JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'tc1',
          ),
          toolName: 'bash',
          labelTemplate: r'Continuing in background: ${command}',
          labelArguments: {'command': 'sleep 30'},
        ),
      ).details;

      expect(details.shellCallId, 'tc1');
      final facts = _sections<FactsSection>(details).single;
      expect(facts.facts.single.label, 'command');
      expect(facts.facts.single.value, 'sleep 30');
    });

    test('a settled report still says what it was asked to run', () {
      final details = JobReportTimelineItem(
        id: 's1',
        timestamp: _t0,
        report: const DeliveredJobReport(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'tc1',
          ),
          toolName: 'bash',
          succeeded: true,
          body: 'output',
          labelTemplate: r'Finished: ${command}',
          labelArguments: {'command': 'sleep 30'},
        ),
      ).details;

      expect(details.content.first, isA<TextSection>());
      expect(
        _sections<FactsSection>(details).single.facts.single.value,
        'sleep 30',
      );
    });
  });

  group('tool calls', () {
    test('are titled by the tool, not by whoever called it', () {
      expect(_tool().details.title, 'calculator');
    });

    test('lay arguments out as facts', () {
      final facts = _sections<FactsSection>(_tool().details).single;
      expect(facts.facts.single.label, 'expression');
      expect(facts.facts.single.value, '2+2');
    });

    test('flatten a nested argument into dotted rows', () {
      final facts = _sections<FactsSection>(
        _tool(
          arguments: const {
            'edits': {'path': 'a.dart', 'line': 42},
          },
        ).details,
      ).single;
      expect(facts.facts.map((f) => (f.label, f.value)), [
        ('edits.path', 'a.dart'),
        ('edits.line', '42'),
      ]);
    });

    test('index list arguments as they flatten', () {
      final facts = _sections<FactsSection>(
        _tool(
          arguments: const {
            'paths': ['a.dart', 'b.dart'],
          },
        ).details,
      ).single;
      expect(facts.facts.map((f) => (f.label, f.value)), [
        ('paths[0]', 'a.dart'),
        ('paths[1]', 'b.dart'),
      ]);
    });

    test('put elapsed time on the meta line, not inside the output', () {
      final details = _tool(
        result: const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'calculator',
          content: '4',
          elapsedMs: 35,
        ),
      ).details;

      expect(
        details.measurements.map((m) => m.displayAt(_t0)),
        contains('35ms'),
      );
      expect(
        _sections<TextSection>(details).single.text,
        '4',
        reason: 'the value is the value; timing is metadata',
      );
    });

    test('offer the shell keyed by the call', () {
      expect(_tool(name: 'bash').details.shellCallId, 'tc1');
    });

    test('label a failure as an error', () {
      final details = _tool(
        result: const ToolCallFailed(
          callId: 'tc1',
          toolName: 'calculator',
          message: 'boom',
        ),
      ).details;
      final text = _sections<TextSection>(details).single;
      expect(text.label, 'Error');
      expect(text.accent, DetailAccent.error);
      expect(details.pill, _toolPill('✗', 'calculator'));
    });

    test('label an interruption as one', () {
      final details = _tool(
        result: const ToolCallCanceled(
          callId: 'tc1',
          toolName: 'calculator',
          message: 'stopped',
        ),
      ).details;
      expect(details.pill, _toolPill('⚠', 'calculator'));
      expect(_sections<TextSection>(details).single.label, 'Interrupted');
    });

    test('list the sources a stored body credits, in its order', () {
      final details = _tool(
        result: const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'wikipedia_search',
          content: '2 topics',
          contribution: StoredOutputContribution(
            summary: '2 topics',
            lines: 2,
            chars: 20,
            sources: [
              Source(url: 'https://example.com', title: 'Example'),
              Source(url: 'https://other.com'),
            ],
          ),
        ),
      ).details;

      final links = _sections<LinksSection>(details).single;
      expect(links.links.map((link) => link.url), [
        'https://example.com',
        'https://other.com',
      ]);
      expect(links.links.first.title, 'Example');
      expect(
        details.content.indexWhere((s) => s is LinksSection),
        greaterThan(
          details.content.indexWhere((s) => s is StoredOutputSection),
        ),
      );
    });

    test('show the changed file as a diff after the live body', () {
      final details = _tool(
        result: ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'edit',
          content: 'Replaced 1 occurrence',
          contribution: _change('lib/a.dart'),
        ),
      ).details;

      final diff = _sections<DiffSection>(details).single;
      expect(diff.path, 'lib/a.dart');
      expect(diff.callId, 'tc1');
      expect(diff.lines, 5);
      expect(diff.added, 1);
      expect(diff.removed, 0);
      expect(
        details.content.indexWhere((s) => s is DiffSection),
        greaterThan(details.content.indexWhere((s) => s is TextSection)),
      );
    });

    test('show the created file by its measures after the live body', () {
      final details = _tool(
        result: const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'create',
          content: 'Created lib/new.dart (2 lines).',
          contribution: CreatedFileContribution(
            path: 'lib/new.dart',
            lines: 2,
            chars: 4,
          ),
        ),
      ).details;

      final created = _sections<CreatedFileSection>(details).single;
      expect(created.callId, 'tc1');
      expect(created.path, 'lib/new.dart');
      expect(created.lines, 2);
      expect(created.chars, 4);
      expect(
        details.content.indexWhere((s) => s is CreatedFileSection),
        greaterThan(details.content.indexWhere((s) => s is TextSection)),
      );
    });

    test('let a stored body stand in for the output the model saw', () {
      final details = _tool(
        result: const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'web_fetch',
          content: 'All About Cows\n\nCows are',
          contribution: StoredOutputContribution(
            summary: 'All About Cows',
            lines: 90,
            chars: 5000,
            sources: [Source(url: 'https://cows.example')],
          ),
        ),
      ).details;

      final stored = _sections<StoredOutputSection>(details).single;
      expect(stored.callId, 'tc1');
      expect(stored.summary, 'All About Cows');
      expect(stored.lines, 90);
      expect(stored.chars, 5000);
      expect(details.content.first, same(stored));
      expect(_sections<TextSection>(details), isEmpty);
      expect(_sections<LinksSection>(details), hasLength(1));
    });

    test('a stored body never hides what a failed call said', () {
      final details = _tool(
        result: const ToolCallFailed(
          callId: 'tc1',
          toolName: 'web_fetch',
          message: 'boom',
          contribution: StoredOutputContribution(
            summary: 'partial',
            lines: 1,
            chars: 7,
          ),
        ),
      ).details;

      expect(_sections<StoredOutputSection>(details), isEmpty);
      expect(_sections<TextSection>(details).single.label, 'Error');
    });

    test('show the exit code on the meta line', () {
      expect(_exitDisplays(const ExitedWithCode(3)), contains('exit 3'));
    });

    test('show the signal that killed the command on the meta line', () {
      expect(_exitDisplays(const KilledBySignal(9)), contains('signal 9'));
    });

    test('admit an exit the shell never reported', () {
      expect(_exitDisplays(const ExitUnreported()), contains('exit ?'));
    });

    test('hold no exit slot for a call with no process behind it', () {
      final displays = [
        for (final measurement in _tool(
          result: const ToolCallSucceeded(
            callId: 'tc1',
            toolName: 'calculator',
            content: '4',
          ),
        ).details.measurements)
          measurement.displayAt(_t0),
      ];

      expect(displays, isNot(contains(startsWith('exit'))));
    });

    test('count up from when the call was written while it runs', () {
      final written = _t0.add(const Duration(seconds: 2));
      final details = _tool(
        stat: BlockStat(startedAt: _t0, endedAt: written),
        running: true,
      ).details;

      expect(
        details.measurements.map(
          (measurement) =>
              measurement.displayAt(written.add(const Duration(seconds: 3))),
        ),
        contains('3s'),
      );
    });

    test('say nothing of what the model spent writing the call', () {
      final displays = [
        for (final measurement in _tool(
          stat: BlockStat(
            startedAt: _t0,
            endedAt: _t0.add(const Duration(milliseconds: 500)),
            tokenCount: 10,
          ),
        ).details.measurements)
          measurement.displayAt(_t0),
      ];

      expect(displays.where((display) => display.contains('tok')), isEmpty);
    });

    test('still list the files a failed call changed', () {
      final details = _tool(
        result: ToolCallFailed(
          callId: 'tc1',
          toolName: 'edit',
          message: 'boom',
          contribution: _change('lib/a.dart'),
        ),
      ).details;

      expect(_sections<DiffSection>(details).single.path, 'lib/a.dart');
      expect(details.accent, DetailAccent.error);
    });

    test('offer no links when nothing contributed one', () {
      expect(_sections<LinksSection>(_tool().details), isEmpty);
    });
  });

  group('other rows', () {
    // The number the marker exists to report was not shown at all before.
    test('a compaction marker reports what it folded away', () {
      final facts = _sections<FactsSection>(
        CompactionMarkerTimelineItem(
          id: 'c1',
          timestamp: _t0,
          summary: 'note',
          tokensBefore: 1234,
        ).details,
      ).single;
      expect(facts.facts.single.value, contains('1,234'));
    });

    test('a compaction marker shows its reasoning before its summary', () {
      final texts = _sections<TextSection>(
        CompactionMarkerTimelineItem(
          id: 'c1',
          timestamp: _t0,
          summary: 'note',
          summaryReasoning: 'why',
          tokensBefore: 1,
        ).details,
      );
      expect(texts.map((t) => t.label), ['Reasoning', 'Summary']);
    });

    // Selecting a notice used to render a header and nothing else.
    test('a notice shows its text', () {
      final texts = _sections<TextSection>(
        NoticeTimelineItem(
          id: 'n1',
          timestamp: _t0,
          text: 'welcome',
        ).details,
      );
      expect(texts.single.text, 'welcome');
    });

    test('an agent message shows its words and who sent them', () {
      const message = AgentMessage(
        from: 'call-1',
        name: AgentName('RSRCH'),
        body: TextBody('found it'),
      );
      final item = AgentMessageTimelineItem(
        id: 'am1',
        timestamp: _t0,
        message: message,
      );
      final details = item.details;

      expect(details.title, 'Message from RSRCH');
      expect(_sections<TextSection>(details).single.text, 'found it');
      expect(
        _sections<FactsSection>(details).single.facts.single.value,
        'call-1',
      );
      expect(
        _sections<TextSection>(details.seenIn(DetailsView.debug)).single.text,
        composeAgentMessageText([message]),
      );
    });

    // It used to be one line of `displayName (modelId)`.
    test('a model card lays out as a facts table', () {
      final facts = _sections<FactsSection>(
        ModelCardTimelineItem(
          id: 'mc1',
          timestamp: _t0,
          card: const ModelSnapshot.remote(
            modelId: 'org/model',
            displayName: 'Model',
            contextSize: 4096,
            provider: 'OpenRouter',
          ),
        ).details,
      ).single;
      expect(facts.facts.map((f) => f.label), ['model', 'provider', 'context']);
    });

    test('a settled job shows how its process ended', () {
      final displays = [
        for (final measurement in BackgroundJobTimelineItem(
          id: 'j1',
          timestamp: _t0,
          job: const JobRunningInBackground(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'tc1',
            ),
            toolName: 'bash',
          ),
          settled: const DeliveredJobReport(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'tc1',
            ),
            toolName: 'bash',
            succeeded: false,
            body: 'Exited with code 4.',
            contribution: ExitContribution(status: ExitedWithCode(4)),
          ),
        ).details.measurements)
          measurement.displayAt(_t0),
      ];

      expect(displays, contains('exit 4'));
    });

    test('a job report shows how its process ended', () {
      final displays = [
        for (final measurement in JobReportTimelineItem(
          id: 's1',
          timestamp: _t0,
          report: const DeliveredJobReport(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'tc1',
            ),
            toolName: 'bash',
            succeeded: false,
            body: 'Killed by signal 9.',
            contribution: ExitContribution(status: KilledBySignal(9)),
          ),
        ).details.measurements)
          measurement.displayAt(_t0),
      ];

      expect(displays, contains('signal 9'));
    });

    test('a running background job says so, and offers its shell', () {
      final details = BackgroundJobTimelineItem(
        id: 'j1',
        timestamp: _t0,
        job: const JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'tc1',
          ),
          toolName: 'bash',
        ),
      ).details;

      expect(details.title, 'bash');
      expect(details.pill, _toolPill('●', 'bash'));
      expect(details.shellCallId, 'tc1');
    });

    test('a message keeps its source and its merged stats', () {
      final details = MessageTimelineItem(
        id: 'm1',
        role: Role.user,
        timestamp: _t0,
        blocks: [
          TranscriptParagraphBlock(
            id: TranscriptBlockId.v7(),
            text: 'hello ',
            stat: BlockStat(
              startedAt: _t0,
              endedAt: _t0.add(const Duration(milliseconds: 500)),
              tokenCount: 3,
            ),
          ),
          TranscriptParagraphBlock(
            id: TranscriptBlockId.v7(),
            text: 'there',
            stat: BlockStat(
              startedAt: _t0.add(const Duration(milliseconds: 500)),
              endedAt: _t0.add(const Duration(milliseconds: 900)),
              tokenCount: 4,
            ),
          ),
        ],
      ).details;

      expect(details.title, 'You');
      expect(_sections<TextSection>(details).single.text, 'hello there');
      expect(
        details.measurements.map((m) => m.displayAt(_t0)),
        contains('7 tok'),
      );
      expect(
        details.measurements.map((m) => m.displayAt(_t0)),
        contains('900ms'),
      );
    });
  });

  test('a message is titled and tinted by its sender', () {
    final titles = {
      Role.user: 'You',
      Role.assistant: 'Bestie',
      Role.system: 'System',
      Role.tool: 'System',
    };
    final accents = {
      Role.user: DetailAccent.success,
      Role.assistant: DetailAccent.emphasis,
      Role.system: DetailAccent.emphasis,
      Role.tool: DetailAccent.emphasis,
    };
    for (final role in Role.values) {
      final details = MessageTimelineItem(
        id: 'm1',
        role: role,
        timestamp: _t0,
        blocks: const [],
      ).details;
      expect(details.title, titles[role], reason: '$role');
      expect(details.accent, accents[role], reason: '$role');
    }
  });

  test('a message that is only a thought reads as reasoning', () {
    final details = MessageTimelineItem(
      id: 'm1',
      role: Role.assistant,
      timestamp: _t0,
      blocks: [
        TranscriptReasoningBlock(
          id: TranscriptBlockId.v7(),
          text: 'hmm',
          stat: BlockStat(
            startedAt: _t0,
            endedAt: _t0.add(const Duration(milliseconds: 1200)),
          ),
        ),
      ],
    ).details;

    expect(details.title, isEmpty);
    expect(details.accent, DetailAccent.muted);
    expect(details.pill, _toolPill('✓', 'reasoned'));
    expect(_sections<TextSection>(details).map((section) => section.text), [
      'hmm',
    ]);
  });

  test('a message renders its thought, then its body', () {
    final details = MessageTimelineItem(
      id: 'm1',
      role: Role.assistant,
      timestamp: _t0,
      blocks: [
        TranscriptReasoningBlock(
          id: TranscriptBlockId.v7(),
          text: 'hmm',
          stat: BlockStat(
            startedAt: _t0,
            endedAt: _t0.add(const Duration(milliseconds: 1200)),
          ),
        ),
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'so'),
      ],
    ).details;

    final sections = _sections<TextSection>(details);
    expect(sections.map((section) => section.label), [
      'Thought for 1.2s',
      null,
    ]);
    expect(sections.map((section) => section.text), ['hmm', 'so']);
    expect(sections.map((section) => section.form), [
      TextForm.prose,
      TextForm.prose,
    ]);
  });

  group('badges agree with the chat list', () {
    test('a failed call is marked failed', () {
      final badge = ActivityBadge.fromTimelineItem(
        _tool(
          result: const ToolCallFailed(
            callId: 'tc1',
            toolName: 'calculator',
            message: 'boom',
          ),
        ),
      );
      expect(badge?.glyph, '✗');
      expect(badge?.accent, DetailAccent.error);
    });

    test('a running call is marked running', () {
      final badge = ActivityBadge.fromTimelineItem(
        ReasoningStubTimelineItem(
          id: 'r1',
          timestamp: _t0,
          text: '',
          running: true,
        ),
      );
      expect(badge?.accent, DetailAccent.running);
    });

    // The header wears exactly what the row wears; that is what makes
    // clicking a red ✗ land you on a red ✗.
    test('the details header wears the row badge', () {
      final item = _tool(
        result: const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'calculator',
          content: '4',
        ),
      );
      final badge = ActivityBadge.fromTimelineItem(item);
      final details = item.details;
      expect(details.pill, _toolPill(badge!.glyph, 'calculator'));
      expect(details.accent, badge.accent);
    });

    test('a settled agent wears how its run ended', () {
      AgentMessageTimelineItem settled(RunOutcome outcome) =>
          AgentMessageTimelineItem(
            id: 'am1',
            timestamp: _t0,
            message: AgentMessage(
              from: 'call-1',
              name: const AgentName('RSRCH'),
              body: SettledBody(outcome),
            ),
          );
      ActivityBadge? badgeOf(RunOutcome outcome) =>
          ActivityBadge.fromTimelineItem(settled(outcome));

      expect(
        badgeOf(const RunFinished(tokens: 1))?.accent,
        DetailAccent.success,
      );
      expect(
        badgeOf(const RunFailed(summary: 'x'))?.accent,
        DetailAccent.error,
      );
      expect(badgeOf(const RunStopped())?.glyph, '⚠');
      expect(badgeOf(const RunStopped())?.accent, DetailAccent.muted);
      expect(
        settled(const RunFailed(summary: 'x')).details.accent,
        DetailAccent.error,
      );
    });

    test('a plain message carries no status badge', () {
      expect(
        ActivityBadge.fromTimelineItem(
          NoticeTimelineItem(id: 'n1', timestamp: _t0, text: 'x'),
        ),
        isNull,
      );
    });
  });

  group('text reads in the form it came in', () {
    test('tool output, errors and interruptions are verbatim', () {
      for (final result in <ToolCallResponse>[
        const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'calculator',
          content: '# 4',
        ),
        const ToolCallFailed(
          callId: 'tc1',
          toolName: 'calculator',
          message: 'boom',
        ),
        const ToolCallCanceled(
          callId: 'tc1',
          toolName: 'calculator',
          message: 'stopped',
        ),
      ]) {
        final text = _sections<TextSection>(
          _tool(result: result).details,
        ).single;
        expect(text.form, TextForm.verbatim, reason: '$result');
      }
    });

    test('what the model was sent is verbatim', () {
      final item = _tool(
        result: const ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'calculator',
          content: '# 4',
        ),
      );
      final text = _sections<TextSection>(
        item.details.seenIn(DetailsView.debug),
      ).single;
      expect(text.form, TextForm.verbatim);
    });
  });

  group('the pill says what kind of row it is', () {
    test('reasoning is reasoning, then a muted reasoned', () {
      ReasoningStubTimelineItem reasoning({required bool running}) =>
          ReasoningStubTimelineItem(
            id: 'r1',
            timestamp: _t0,
            text: 'x',
            running: running,
          );
      expect(
        reasoning(running: true).details.pill,
        isA<RunningPill>().having((pill) => pill.label, 'label', 'reasoning'),
      );
      final settled = reasoning(running: false).details;
      expect(settled.pill, _toolPill('✓', 'reasoned'));
      expect(settled.title, isEmpty);
      expect(settled.accent, DetailAccent.muted);
    });

    test('a job report wears its outcome and its tool', () {
      final details = JobReportTimelineItem(
        id: 's1',
        timestamp: _t0,
        report: const DeliveredJobReport(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'c1',
          ),
          toolName: 'Research',
          succeeded: true,
          body: 'findings',
        ),
      ).details;
      expect(details.pill, _toolPill('✓', 'Research'));
      expect(details.title, 'Research');
    });

    test('messages, notices, model cards and compaction carry none', () {
      final items = <TimelineItem>[
        MessageTimelineItem(
          id: 'm1',
          role: Role.user,
          timestamp: _t0,
          blocks: const [],
        ),
        NoticeTimelineItem(id: 'n1', timestamp: _t0, text: 'x'),
        CompactionMarkerTimelineItem(
          id: 'c1',
          timestamp: _t0,
          summary: 'note',
          tokensBefore: 1,
        ),
      ];
      for (final item in items) {
        expect(item.details.pill, isNull, reason: '$item');
      }
    });

    test("a tool call's title is its row label", () {
      final item = ToolActivityTimelineItem(
        id: 't1',
        timestamp: _t0,
        stat: BlockStat(startedAt: _t0, endedAt: _t0),
        toolCall: const ToolCallDefault(
          id: 'tc1',
          name: 'calculator',
          arguments: {'expression': '2+2'},
        ),
        labelTemplate: r'Calculated ${expression}',
      );
      expect(item.details.title, 'Calculated 2+2');
    });

    test('a call without a label template is titled by its tool', () {
      expect(_tool().details.title, 'calculator');
    });
  });

  group('debug view', () {
    const report = DeliveredJobReport(
      identity: ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: 'tc1',
      ),
      toolName: 'bash',
      succeeded: false,
      body: 'Exited with code 4.',
      contribution: ExitContribution(status: ExitedWithCode(4)),
    );

    List<TextSection> modelInputOf(TimelineItem item) => [
      for (final section in item.details.seenIn(DetailsView.debug).content)
        if (section is TextSection) section,
    ];

    test('the full view is the record', () {
      final item = _tool(result: _succeeded('4'));

      expect(
        item.details.seenIn(DetailsView.normal).content.map(_shapeOf),
        item.details.content.map(_shapeOf),
      );
    });

    test('keeps the spine and swaps only the content', () {
      final item = _tool(result: _succeeded('4'));
      final full = item.details;
      final model = item.details.seenIn(DetailsView.debug);

      expect(model.title, full.title);
      expect(
        model.measurements.map((measurement) => measurement.displayAt(_t0)),
        full.measurements.map((measurement) => measurement.displayAt(_t0)),
      );
      expect(model.properties.map(_shapeOf), full.properties.map(_shapeOf));
      expect(model.pill, _toolPill('✓', 'calculator'));
    });

    final results = <String, ToolCallResponse>{
      'succeeded': _succeeded('4'),
      'failed': const ToolCallFailed(
        callId: 'tc1',
        toolName: 'calculator',
        message: 'boom',
        content: 'partial',
      ),
      'canceled': const ToolCallCanceled(
        callId: 'tc1',
        toolName: 'calculator',
        message: 'stopped',
      ),
    };
    for (final MapEntry(key: name, value: result) in results.entries) {
      test('a $name tool call shows exactly what the model received', () {
        final sections = modelInputOf(_tool(result: result));

        expect(sections.single.text, result.modelText);
        expect(sections.single.label, isNull);
      });
    }

    test('a shell call offers no terminal, so none mounts', () {
      final details = _tool(
        name: 'bash',
        result: _succeeded('4'),
      ).details.seenIn(DetailsView.debug);

      expect(details.shellCallId, isNull);
    });

    test('an unanswered tool call is empty, not absent', () {
      expect(_tool().details.seenIn(DetailsView.debug).content, isEmpty);
    });

    test('a job report is the job tag the model was sent', () {
      final sections = modelInputOf(
        JobReportTimelineItem(id: 's1', timestamp: _t0, report: report),
      );

      expect(sections.single.text, composeJobReportText([report]));
    });

    test('a settled background job is its report as the model saw it', () {
      final sections = modelInputOf(
        BackgroundJobTimelineItem(
          id: 'j1',
          timestamp: _t0,
          job: const JobRunningInBackground(
            identity: ToolCallIdentity(
              conversationId: 'conversation',
              agentId: 'agent',
              responseId: 'r',
              callId: 'tc1',
            ),
            toolName: 'bash',
          ),
          settled: report,
        ),
      );

      expect(sections.single.text, composeJobReportText([report]));
    });

    test('a running background job has given the model nothing yet', () {
      final content = BackgroundJobTimelineItem(
        id: 'j1',
        timestamp: _t0,
        job: const JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: 'conversation',
            agentId: 'agent',
            responseId: 'r',
            callId: 'tc1',
          ),
          toolName: 'bash',
        ),
      ).details.seenIn(DetailsView.debug).content;

      expect(content, isEmpty);
    });

    test(
      'a compaction is the framed summary, still streaming while it folds',
      () {
        final sections = modelInputOf(
          CompactionMarkerTimelineItem(
            id: 'c1',
            timestamp: _t0,
            summary: 'note',
            summaryReasoning: 'why',
            tokensBefore: 1234,
            running: true,
          ),
        );

        expect(sections.single.text, composeCompactionMemoryText('note'));
        expect(sections.single.streaming, isTrue);
      },
    );

    test('a message is its raw thought and body', () {
      final item = MessageTimelineItem(
        id: 'm1',
        role: Role.assistant,
        timestamp: _t0,
        blocks: [
          TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: '*hmm*'),
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: '**hi**'),
        ],
      );

      final sections = modelInputOf(item);

      expect(sections.map((section) => section.text), ['*hmm*', '**hi**']);
      expect(sections.map((section) => section.label), [
        item.details.content.whereType<TextSection>().first.label,
        null,
      ]);
      expect(
        sections.map((section) => section.form),
        everyElement(TextForm.source),
      );
    });

    test('reasoning is its raw text, streaming while live', () {
      final section = modelInputOf(
        ReasoningStubTimelineItem(
          id: 'r1',
          timestamp: _t0,
          text: '*hmm*',
          running: true,
        ),
      ).single;

      expect(section.text, '*hmm*');
      expect(section.form, TextForm.source);
      expect(section.streaming, isTrue);
    });

    test('only rows with a raw form offer the debug view', () {
      final debuggable = <TimelineItem>[
        MessageTimelineItem(
          id: 'm1',
          role: Role.assistant,
          timestamp: _t0,
          blocks: const [],
        ),
        ReasoningStubTimelineItem(id: 'r1', timestamp: _t0, text: 'x'),
        _tool(),
        JobReportTimelineItem(id: 's1', timestamp: _t0, report: report),
        CompactionMarkerTimelineItem(
          id: 'c1',
          timestamp: _t0,
          summary: 'note',
          tokensBefore: 1,
        ),
      ];
      final plain = <TimelineItem>[
        ToolCallDraftTimelineItem(id: 'd1', timestamp: _t0),
        NoticeTimelineItem(id: 'n1', timestamp: _t0, text: 'x'),
        ModelCardTimelineItem(
          id: 'mc1',
          timestamp: _t0,
          card: const ModelSnapshot.remote(
            modelId: 'org/model',
            displayName: 'Model',
            contextSize: 4096,
            provider: 'OpenRouter',
          ),
        ),
      ];
      for (final view in DetailsView.values) {
        for (final item in debuggable) {
          expect(item.details.seenIn(view).debuggable, isTrue, reason: '$item');
        }
        for (final item in plain) {
          expect(
            item.details.seenIn(view).debuggable,
            isFalse,
            reason: '$item',
          );
        }
      }
    });

    test('a row with no raw form reads the same in both views', () {
      final item = NoticeTimelineItem(id: 'n1', timestamp: _t0, text: 'x');

      expect(
        item.details.seenIn(DetailsView.debug).content.map(_shapeOf),
        item.details.content.map(_shapeOf),
      );
    });
  });
}

/// What a section is and says, since sections compare by identity.
String _shapeOf(DetailSection section) => switch (section) {
  TextSection(:final label, :final text) => 'text $label: $text',
  FactsSection(:final facts) => [
    for (final fact in facts) '${fact.label}=${fact.value}',
  ].join(' '),
  _ => '${section.runtimeType}',
};

ToolCallSucceeded _succeeded(String content) => ToolCallSucceeded(
  callId: 'tc1',
  toolName: 'calculator',
  content: content,
  elapsedMs: 35,
);

Matcher _toolPill(String glyph, String name) => isA<ToolPill>()
    .having((pill) => pill.glyph, 'glyph', glyph)
    .having((pill) => pill.name, 'name', name);
