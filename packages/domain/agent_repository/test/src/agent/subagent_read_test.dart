import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import 'agent_test_support.dart';

void main() {
  setUpAll(registerFallbacks);

  test('a fresh read can see verification without changing admitted input', () {
    const identity = ToolCallIdentity(
      conversationId: 'history',
      agentId: primaryAgentSessionId,
      responseId: 'turn',
      callId: 'job',
    );
    const unknown = DeliveredJobReport(
      identity: identity,
      toolName: 'bash',
      succeeded: false,
      unknown: true,
      body: 'Interrupted',
    );
    const verified = DeliveredJobReport(
      identity: identity,
      toolName: 'bash',
      succeeded: true,
      body: 'Done',
    );
    final row = JobReportEntry(
      id: 'job-row',
      timestamp: DateTime.utc(2026),
      responseId: 0,
      reports: const [unknown],
    );
    final page = SubagentReadView.visible(
      [row],
      scope: 'voice',
      verified: {identity: verified},
    );
    expect(page.blocks.single.text, '[bash] succeeded');
    expect(row.reports.single.unknown, isTrue);
  });

  late MockConversationStore store;
  late MockAgentRuntime runtime;
  late MockAgent primary;
  late StreamController<AgentRuntimeEvent> events;
  late AgentRepository repository;

  AgentRepository build({SessionRestored? initial}) => AgentRepository(
    workingDirectory: '/work',
    configuration: testAgentConfiguration,
    toolDefinitions: offering(),
    subagentToolDefinitions: offering(),
    session: openTestSession(store, initial: initial),
    images: MockConversationImages(),
    catalog: MockConversationCatalog(),
    layout: testLayout,
    subagentSystemPromptBuilder: const FixedSubagentSystemPromptBuilder(
      'subagent prompt',
    ),
    compactionPromptContentBuilder: const FixedCompactionPromptContentBuilder(
      testCompactionPromptContent,
    ),
  );

  setUp(() {
    store = MockConversationStore();
    events = StreamController<AgentRuntimeEvent>.broadcast();
    runtime = MockAgentRuntime();
    primary = MockAgent();
    when(
      () => runtime.disposeAgent(primary),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    when(() => runtime.pool).thenAnswer((_) => const Stream.empty());
    when(() => runtime.spend).thenAnswer((_) => const Stream.empty());
    when(() => primary.handle).thenReturn(agentHandle);
    when(() => primary.kind).thenReturn(AgentKind.primary);
    when(() => primary.events).thenAnswer((_) => events.stream);
    when(
      () => primary.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer((_) async => const RunAccepted());
    when(primary.cancel).thenAnswer((_) async => const CancelAccepted());
    when(
      () => runtime.startPrimary(config: any(named: 'config')),
    ).thenAnswer((_) async => StartPrimaryStarted(primary));
    repository = build();
  });

  tearDown(() async {
    await repository.dispose();
    await events.close();
  });

  Future<SubagentRead> read({
    String id = 'call',
    String? after,
    bool wholeTranscript = false,
    int maxChars = testMaxToolCallCharacters,
  }) => repository.readSubagent(
    id: id,
    wholeTranscript: wholeTranscript,
    maxChars: maxChars,
    after: after,
  );

  SubagentReadPage pageOf(SubagentRead read) => read is SubagentReadPage
      ? read
      : fail('Expected a page, got ${read.runtimeType}.');

  void storeEntries(List<ConversationEntry> entries) {
    final old = repository;
    addTearDown(old.dispose);
    repository = build(
      initial: restoredSession(agentId: 'call', entries: entries),
    );
  }

  /// Stores an assistant answer of [texts] under `call`, and hands back the
  /// cursor of each of its blocks in order.
  List<String> storeAnswer(List<String> texts) {
    final blocks = [
      for (final text in texts)
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text),
    ];
    storeEntries([
      MessageEntry(
        id: 'e-answer',
        timestamp: DateTime.utc(2025),
        responseId: 0,
        entry: TranscriptEntry(
          id: TranscriptEntryId.v7(),
          role: Role.assistant,
          blocks: blocks,
        ),
      ),
    ]);
    return [for (final block in blocks) block.id.value.uuid];
  }

  test('reports a subagent that never ran in this conversation', () async {
    expect(await read(), isA<SubagentReadUnknown>());
  });

  test('reports a subagent that is still working', () async {
    final subagent = MockAgent();
    final subagentEvents = StreamController<AgentRuntimeEvent>.broadcast();
    addTearDown(subagentEvents.close);
    when(() => subagent.handle).thenReturn(subagentHandle);
    when(() => subagent.kind).thenReturn(AgentKind.subagent);
    when(() => subagent.events).thenAnswer((_) => subagentEvents.stream);
    when(
      () => subagent.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer((_) async => const RunAccepted());
    when(subagent.cancel).thenAnswer((_) async => const CancelAccepted());
    when(
      () => runtime.startSubagent(
        config: any(named: 'config'),
        label: any(named: 'label'),
      ),
    ).thenAnswer((_) async => StartSubagentStarted(subagent));
    when(
      () => runtime.disposeAgent(subagent),
    ).thenAnswer((_) async => const DisposeAgentDisposed());

    await repository.bindRuntime(runtime, contextSize: 1024);
    await repository.startSubagent(
      parent: primaryAgentSessionId,
      id: 'call',
      name: const AgentName('SUB'),
      prompt: 'Investigate',
    );
    await pump();

    expect(await read(), isA<SubagentReadBusy>());
    verifyNever(store.read);
  });

  test(
    'an archived transcript is scoped to its producing agent and open',
    () async {
      storeAnswer(['old answer']);
      expect(
        await read(id: 'other', wholeTranscript: true),
        isA<SubagentReadUnknown>(),
      );
      await repository.dispose();
      repository = build();
      expect(await read(wholeTranscript: true), isA<SubagentReadUnknown>());
    },
  );

  test('incremental visible reads keep supplementary characters intact', () {
    final prefix = 'a' * 511;
    final view = SubagentReadView.visible([
      msgUser('$prefix🌲tail'),
    ], scope: 'scope');
    final first = pageOf(
      view.recent(maxChars: 521, activity: 'work', after: view.origin),
    );
    expect(first.text, '[YOU] $prefix');
    expect(first.remaining, 1);
    final next = pageOf(
      view.recent(maxChars: 30, activity: 'work', after: first.next),
    );
    expect(next.text, '[YOU] 🌲tail');
    expect(next.remaining, 0);
    expect(
      view.recent(maxChars: 5, activity: 'work', after: first.next),
      isA<SubagentReadBlockTooWide>().having(
        (result) => result.chars,
        'total required characters',
        'work'.length + next.text.length,
      ),
    );
  });

  test('reads the stored answer once the roster has been cleared', () async {
    storeAnswer(['The answer.']);
    await repository.clearSettledSubagents();

    expect(pageOf(await read()).text, 'The answer.');
    expect(repository.subagents, isEmpty);
  });

  test('reads the conversation the primary is in', () async {
    storeAnswer(['The answer.']);

    await read();

    verifyNever(store.read);
  });

  test('names no cursor when the whole answer fits', () async {
    storeAnswer(['One paragraph.', 'And another.']);

    final page = pageOf(await read());

    expect(page.text, 'One paragraph.\n\nAnd another.');
    expect(page.next, isNull);
    expect(page.remaining, 0);
  });

  test('walks a long answer to the end without repeating a block', () async {
    final texts = ['a' * 60, 'b' * 60, 'c' * 60];
    final cursors = storeAnswer(texts);

    final pages = <SubagentReadPage>[];
    String? after;
    for (var reads = 0; reads < texts.length; reads++) {
      final page = pageOf(await read(after: after, maxChars: 100));
      pages.add(page);
      after = page.next;
    }

    expect(pages.map((page) => page.text), texts);
    expect(pages.map((page) => page.next), [cursors[0], cursors[1], null]);
    expect(pages.map((page) => page.remaining), [2, 1, 0]);
  });

  test('job activity shares the budget of every answer page', () {
    const view = SubagentReadView([
      SubagentReadBlock.visible('first-id', 'first'),
      SubagentReadBlock.visible('later-id', 'later'),
    ]);
    const activity = 'running';
    final first = pageOf(view.page(maxChars: 12, activity: activity));
    expect(first.text, 'first');
    expect(first.remaining, 1);
    expect(first.activity, activity);
    expect(
      view.page(maxChars: 11, after: first.next, activity: activity),
      isA<SubagentReadBlockTooWide>().having((r) => r.chars, 'chars', 12),
    );
    final last = pageOf(
      view.page(maxChars: 12, after: first.next, activity: activity),
    );
    expect(last.text, 'later');
    expect(last.next, isNull);
    expect(last.activity, activity);
  });

  test('reports the end once a cursor has reached it', () async {
    final cursors = storeAnswer(['Only one.']);

    expect(await read(after: cursors.single), isA<SubagentReadEnd>());
  });

  test('reports a cursor that names nothing', () async {
    storeAnswer(['The answer.']);

    expect(await read(after: 'not-a-cursor'), isA<SubagentReadCursorLost>());
  });

  test('reports a block wider than the whole allowance', () async {
    storeAnswer(['x' * 400]);

    expect(
      await read(maxChars: 300),
      isA<SubagentReadBlockTooWide>().having(
        (read) => read.chars,
        'chars',
        400,
      ),
    );
  });

  test('reports the end when a subagent produced no answer', () async {
    storeEntries(const []);

    expect(await read(), isA<SubagentReadEnd>());
  });

  test('reads the working history when asked for the transcript', () async {
    storeEntries([
      MessageEntry(
        id: 'e-user',
        timestamp: DateTime.utc(2025),
        responseId: 0,
        entry: userTE('Investigate'),
      ),
      MessageEntry(
        id: 'e-call',
        timestamp: DateTime.utc(2025),
        responseId: 0,
        entry: TranscriptEntry(
          id: TranscriptEntryId.v7(),
          role: Role.assistant,
          blocks: [
            TranscriptReasoningBlock(
              id: TranscriptBlockId.v7(),
              text: 'private deliberation',
            ),
            TranscriptToolCallBlock(
              id: TranscriptBlockId.v7(),
              stat: BlockStat(
                startedAt: DateTime.utc(2026),
                endedAt: DateTime.utc(2026),
              ),
              toolCall: const ToolCallDefault(
                id: 'agent',
                name: 'agent_watch',
                arguments: {'target': '[expired]'},
              ),
            ),
            TranscriptToolCallResponseBlock(
              id: TranscriptBlockId.v7(),
              response: const ToolCallSucceeded(
                callId: 'agent',
                toolName: 'agent_watch',
                content: 'Registered watch.',
              ),
            ),
            TranscriptToolCallBlock(
              id: TranscriptBlockId.v7(),
              stat: BlockStat(
                startedAt: DateTime.utc(2026),
                endedAt: DateTime.utc(2026),
              ),
              toolCall: const ToolCallDefault(
                id: 'inner',
                name: 'read_file',
                arguments: {'path': 'main.dart'},
              ),
            ),
            TranscriptToolCallResponseBlock(
              id: TranscriptBlockId.v7(),
              response: const ToolCallSucceeded(
                callId: 'inner',
                toolName: 'read_file',
                content: 'void main() {}',
              ),
            ),
          ],
        ),
      ),
      MessageEntry(
        id: 'e-answer',
        timestamp: DateTime.utc(2025),
        responseId: 0,
        entry: asstTE('It is a main function.'),
      ),
    ]);

    final page = pageOf(await read(wholeTranscript: true));

    expect(page.text, contains('[user] Investigate'));
    expect(page.text, isNot(contains('private deliberation')));
    expect(page.text, contains('[tool call] agent_watch {target: [expired]}'));
    expect(page.text, contains('[tool result] Registered watch.'));
    expect(page.text, contains('[tool call] read_file'));
    expect(page.text, contains('[tool result] void main() {}'));
    expect(page.text, contains('[assistant] It is a main function.'));
  });

  test('reads only the final answer by default', () async {
    storeEntries([
      MessageEntry(
        id: 'e-user',
        timestamp: DateTime.utc(2025),
        responseId: 0,
        entry: userTE('Investigate'),
      ),
      MessageEntry(
        id: 'e-answer',
        timestamp: DateTime.utc(2025),
        responseId: 0,
        entry: asstTE('It is a main function.'),
      ),
    ]);

    expect(pageOf(await read()).text, 'It is a main function.');
  });
}
