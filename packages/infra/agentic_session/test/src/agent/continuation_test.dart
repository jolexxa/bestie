import 'dart:async';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import 'agent_test_support.dart';

class _Client extends Mock implements CompletionClient {}

void main() {
  setUpAll(() {
    registerFallbacks();
    registerFallbackValue(const CompletionRequest(model: '', messages: []));
    registerFallbackValue(CancellationToken.none);
  });

  late AgentSession session;
  late AgenticSession history;
  late List<StreamController<CompletionEvent>> streams;
  late List<CompletionRequest> requests;

  setUp(() async {
    streams = [];
    requests = [];
    final client = _Client();
    when(
      () => client.complete(
        any(),
        cancellationToken: any(named: 'cancellationToken'),
        permit: any(named: 'permit'),
      ),
    ).thenAnswer((invocation) {
      final permit = invocation.namedArguments[#permit] as LaunchPermit;
      expect(permit.consume(), isTrue);
      final stream = StreamController<CompletionEvent>();
      requests.add(invocation.positionalArguments.single as CompletionRequest);
      streams.add(stream);
      return stream.stream;
    });
    final runtime = CompletionAgentRuntime.perAgentWindow(
      client: client,
      options: const AgentRuntimeOptions(modelId: 'test', contextWindow: 100),
      planner: const SubmissionPlanner.unmeasured(),
    );
    addTearDown(runtime.dispose);
    const options = TurnOptions.baseline('test');
    final started = await runtime.startPrimary(
      config: options.toAgentConfig(compactionRatio: 0.5, tools: const []),
    );
    final tools = MockPendingToolCalls();
    when(() => tools.progress).thenAnswer((_) => const Stream.empty());
    history = openTestSession(MockConversationStore());
    addTearDown(history.close);
    session =
        AgentSession(
          session: history,
          id: primaryAgentSessionId,
          compactionRatio: 0.5,
          maxOutputChars: testMaxToolCallCharacters,
          tools: tools,
          snapshots: MockSnapshotReader(),
        )..attach(
          (started as StartPrimaryStarted).agent,
          options: options,
          toolDefinitions: ToolDefinitions([]),
          compactionPromptContentBuilder:
              const FixedCompactionPromptContentBuilder(
                testCompactionPromptContent,
              ),
          runningSubagents: const [],
        );
    addTearDown(session.dispose);
    expect(session.submit('question'), isTrue);
    await pump();
  });

  Future<void> complete(String text, {int tokens = 3}) async {
    final stream = streams.last
      ..add(CompletionTextDelta(text))
      ..add(CompletionUsageReported(promptTokens: tokens, completionTokens: 1))
      ..add(const CompletionFinished(CompletionStopReason.stop));
    await stream.close();
    await pump();
  }

  test(
    'steering waits for retained text and admits the new message once',
    () async {
      streams.single.add(const CompletionTextDelta('partial'));
      await pump();
      expect(session.submit('steer'), isTrue);
      expect(await session.interrupt(), isA<InterruptionAccepted>());
      await pump();
      expect(session.failure, isNull);
      expect(session.turnSequence, 1);
      expect(requests, hasLength(2));
      expect(
        (requests.last.messages.last as CompletionUserMessage).text,
        'steer',
      );
      expect(
        history.selected.value.entries.values.whereType<MessageEntry>().map(
          (line) => line.entry.role,
        ),
        [Role.user, Role.assistant, Role.user],
      );
      await complete('done');
      expect(session.isAtRest, isTrue);
    },
  );

  for (final manual in [true, false]) {
    test('adopts a summary once, manual = $manual', () async {
      await complete('answer', tokens: 60);
      if (manual) {
        expect(
          await session.beginCompactionTurn(const TurnOptions.baseline('test')),
          isTrue,
        );
      } else {
        expect(session.submit('another'), isTrue);
      }
      await pump();
      expect(requests, hasLength(2));
      await complete('folded');
      expect(session.failure, isNull);
      expect(requests, hasLength(manual ? 2 : 3));
      expect(
        history.selected.value.entries.values.whereType<CompactionEntry>(),
        hasLength(1),
      );
      if (!manual) await complete('continued');
      expect(session.isAtRest, isTrue);
    });
  }
}
