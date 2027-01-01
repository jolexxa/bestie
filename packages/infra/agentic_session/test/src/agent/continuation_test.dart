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

class _Context extends Mock implements CallContext {}

const _read = ToolDefinition(
  name: 'read',
  parameters: {'type': 'object'},
  liveArguments: {'after'},
  description: 'Read',
  onProgress: '',
  onSuccess: '',
  onError: '',
);

void main() {
  setUpAll(() {
    registerFallbacks();
    registerFallbackValue(ToolDefinitions());
    registerFallbackValue(const CompletionRequest(model: '', messages: []));
    registerFallbackValue(CancellationToken.none);
  });

  late AgentSession session;
  late MockPendingToolCalls tools;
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
      config: options.toAgentConfig(compactionRatio: 0.5, tools: const [_read]),
    );
    tools = MockPendingToolCalls();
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
          toolDefinitions: ToolDefinitions([_read]),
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

  for (final compact in [false, true]) {
    test(
      'only execution sees the original cursor, compact=$compact',
      () async {
        final live = _Context();
        when(() => live.text).thenReturn('next page cursor');
        when(() => tools.answer(any())).thenAnswer((invocation) async {
          final call = invocation.positionalArguments.single as String;
          when(() => live.callId).thenReturn(call);
          session.bindContext(live);
          return ToolCallSucceeded(
            callId: call,
            toolName: 'read',
            content: 'page',
          );
        });
        when(() => tools.join(any())).thenAnswer((_) async => []);
        final stream = streams.single
          ..add(
            const CompletionToolCallEmitted(
              CompletionToolCall(
                id: 'wire',
                name: 'read',
                rawArguments: '{"after":"original cursor"}',
              ),
            ),
          )
          ..add(
            CompletionUsageReported(
              promptTokens: compact ? 60 : 3,
              completionTokens: 1,
            ),
          )
          ..add(const CompletionFinished(CompletionStopReason.toolCalls));
        await stream.close();
        await pump();
        final call =
            verify(
                  () => tools.start(
                    captureAny(),
                    responseId: any(named: 'responseId'),
                    definitions: any(named: 'definitions'),
                    maxOutputChars: any(named: 'maxOutputChars'),
                  ),
                ).captured.single
                as ToolCall;
        expect(call.arguments['after'], 'original cursor');
        expect(requests, hasLength(2));
        if (compact) {
          final prompt =
              (requests.last.messages.last as CompletionUserMessage).text;
          expect(prompt, contains('question'));
          expect(prompt, isNot(contains('tool_response')));
          expect(prompt, isNot(contains('cursor')));
          await complete('remember the question');
          expect(requests, hasLength(3));
          expect(
            history.selected.value.entries.values
                .whereType<CompactionEntry>()
                .single
                .retainedEntries,
            2,
          );
        }
        final messages = requests.last.messages;
        final replay = messages.whereType<CompletionAssistantMessage>().single;
        expect(replay.toolCalls.single.arguments, {'after': '[expired]'});
        final reply = messages.whereType<CompletionToolResultMessage>().single;
        expect(reply.toolCallId, replay.toolCalls.single.id);
        expect(reply.content, 'page');
        expect(
          messages.whereType<CompletionUserMessage>().map((e) => e.text).join(),
          contains('next page cursor'),
        );
        await complete('ok');
        expect(
          history.selected.value.entries.values
              .whereType<MessageEntry>()
              .expand((e) => e.entry.toolCallBlocks)
              .single
              .toolCall
              .arguments,
          replay.toolCalls.single.arguments,
        );
        final contexts = <LiveContext>{live};
        final outside = RequiredInputs.inWindow(contexts, const []);
        expect(outside.messages, isEmpty);
        expect(contexts, isEmpty);
      },
    );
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
