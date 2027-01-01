import 'package:agent_runtime/agent_runtime.dart';
import 'package:agent_runtime/src/turn/agent_turn_data.dart';
import 'package:agent_runtime/src/turn/agent_turn_input.dart';
import 'package:agent_runtime/src/turn/agent_turn_logic.dart';
import 'package:agent_runtime/src/turn/agent_turn_output.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:clock/clock.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:test/test.dart';

import '../../helpers.dart';

final _fixedNow = DateTime.utc(2026, 3, 4, 5, 6);

const _usageEvent = CompletionUsageReported(
  promptTokens: 40,
  completionTokens: 20,
);

const _requiredRequest = CompletionRequest(
  model: 'test/model',
  messages: [CompletionSystemMessage('Be brief.'), CompletionUserMessage('hi')],
);

SubmissionPlan _submissionPlan({
  CompletionRequest request = _requiredRequest,
  CompletionRequest? requiredRequest,
  List<TranscriptEntry> includedEntries = const [],
}) => SubmissionPlan(
  request: request,
  requiredRequest: requiredRequest ?? request,
  includedEntries: includedEntries,
  candidateMeasurement: const MeasurementUnavailable(),
  budget: SubmissionBudget(request, contextLimit: 100),
);

final class _Harness {
  _Harness({
    List<TranscriptEntry>? entries,
    AgentConfig? agentConfig,
    AgentUsage? usage,
    int contextWindow = 100,
    bool exactAdmission = false,
    TurnGoal goal = TurnGoal.respond,
  }) : data = AgentTurnData(
         handle: primaryHandle,
         config: agentConfig ?? config(),
         goal: goal,
         transcript: transcriptOf(entries ?? [userEntry('hi')]),
         modelId: 'test/model',
         contextWindow: contextWindow,
         exactAdmission: exactAdmission,
         summaryMaxOutputTokens: 256,
         usage: usage,
       ) {
    logic = AgentTurnLogic(data: data);
    final binding = logic.bind()..onOutput<Object>(outputs.add);
    addTearDown(() {
      binding.dispose();
      logic.dispose();
    });
    logic.start();
  }

  factory _Harness.awaitingAdmission({
    List<TranscriptEntry>? entries,
    AgentConfig? agentConfig,
    SubmissionPlan? plan,
  }) {
    final harness =
        _Harness(
            entries: entries,
            agentConfig: agentConfig ?? config(tools: [tool('echo')]),
          )
          ..logic.input(const StepRequested())
          ..logic.input(SubmissionPlanned(plan ?? _submissionPlan()))
          ..drain();
    expect(harness.logic.value, isA<AwaitingAdmissionState>());
    return harness;
  }

  final AgentTurnData data;
  late final AgentTurnLogic logic;
  final List<Object> outputs = [];

  List<Object> drain() {
    final drained = List<Object>.of(outputs);
    outputs.clear();
    return drained;
  }

  void admit([List<TranscriptEntry> entries = const []]) {
    final request = outputs.removeLast() as AdmitStep;
    logic.input(StepAdmissionResolved(request.stepId, StepAdmitted(entries)));
  }

  void event(CompletionEvent event, {int? completionId}) => logic.input(
    CompletionEventReceived(
      completionId: completionId ?? data.completionId,
      event: event,
    ),
  );

  void streamEnded({int? completionId}) => logic.input(
    CompletionStreamEnded(completionId: completionId ?? data.completionId),
  );

  void streamErrored(Object error, {int? completionId}) => logic.input(
    CompletionStreamErrored(
      completionId: completionId ?? data.completionId,
      error: error,
    ),
  );

  void streamText(String text, {CompletionUsageReported usage = _usageEvent}) {
    event(CompletionTextDelta(text));
    event(usage);
    event(const CompletionFinished(CompletionStopReason.stop));
    streamEnded();
  }
}

void main() {
  test('a lone oversized input fails without attempting a summary', () {
    final harness = _Harness(exactAdmission: true)
      ..logic.input(const StepRequested());
    final first = harness.drain().whereType<PlanSubmission>().single;
    expect(first.request.compactionRatio, isNull);
    harness.logic.input(
      SubmissionPlanned(_submissionPlan(request: first.request)),
    );
    harness.event(
      const CompletionFailed(
        CompletionFailure(
          kind: CompletionFailureKind.contextLengthExceeded,
          message: 'full',
          promptTokens: 101,
          effectiveLimit: 100,
        ),
      ),
    );
    expect(harness.logic.value, isA<FailedState>());
    expect(harness.drain().whereType<AgentNeedsCompactionPrompt>(), isEmpty);
  });

  test(
    'exact admission folds once and preserves the unfinished exchange',
    () {
      const pressure = CompletionFailed(
        CompletionFailure(
          kind: CompletionFailureKind.contextLengthExceeded,
          message: 'full',
          promptTokens: 55,
          effectiveLimit: 80,
        ),
      );
      final current = userEntry('inspect');
      final call = assistantEntry(
        toolCalls: [
          const ToolCallDefault(id: 'a', name: 'echo', arguments: {}),
        ],
      );
      final result = toolEntry(
        const ToolCallSucceeded(
          callId: 'a',
          toolName: 'echo',
          content: 'new tool result',
        ),
      );
      final follow = userEntry('also');
      final harness = _Harness(
        exactAdmission: true,
        usage: const AgentUsage(promptTokens: 95, completionTokens: 1),
        entries: [
          userEntry('old'),
          assistantEntry(text: 'done'),
          current,
          call,
          result,
          follow,
        ],
      )..logic.input(const StepRequested());
      final first = harness.drain().whereType<PlanSubmission>().single;
      expect(first.request.compactionRatio, 0.5);
      harness.logic.input(
        SubmissionPlanned(_submissionPlan(request: first.request)),
      );
      harness.event(pressure);
      final started = harness
          .drain()
          .whereType<AgentCompactionStarted>()
          .single;
      expect(started.tokensBefore, 55);
      expect(started.compactAt, 40);
      harness.logic.input(
        const CompactionPromptSubmitted(content: compactionContent),
      );
      final summary = harness.drain().whereType<CompletionRequested>().single;
      expect(summary.request.compactionRatio, isNull);
      final material =
          (summary.request.messages.last as CompletionUserMessage).text;
      expect(material, contains('old'));
      expect(material, isNot(contains('inspect')));
      expect(material, isNot(contains('new tool result')));
      harness
        ..streamText('memory')
        ..drain();
      harness.logic.input(
        const CheckpointAcknowledged(),
      );
      harness.admit();
      final retry = harness.drain().whereType<PlanSubmission>().single.request;
      expect(retry.compactionRatio, isNull);
      expect(
        retry.messages.whereType<CompletionToolResultMessage>().single.content,
        'new tool result',
      );
      final replay = harness.data.transcript;
      expect(replay.activeWindow.skip(1).map((e) => e.id), [
        current.id,
        call.id,
        result.id,
        follow.id,
      ]);
      harness.logic.input(SubmissionPlanned(_submissionPlan(request: retry)));
      harness.event(pressure);
      expect(harness.logic.value, isA<FailedState>());
    },
  );

  group('AgentTurnLogic', () {
    group('submission planning', () {
      SubmissionPlan planWithExtraEntry() => _submissionPlan(
        request: _requiredRequest.appending(const [
          CompletionUserMessage('extra'),
        ]),
        requiredRequest: _requiredRequest,
        includedEntries: [userEntry('extra')],
      );

      test('waits for a plan and accepts optional entries on admission', () {
        final harness = _Harness()..logic.input(const StepRequested());
        expect(harness.drain(), [
          isA<AgentStarted>(),
          isA<AgentStepStarted>(),
          isA<PlanSubmission>(),
        ]);
        expect(harness.logic.value, isA<PlanningSubmissionState>());

        final plan = planWithExtraEntry();
        harness.logic.input(SubmissionPlanned(plan));

        final requested = harness.drain().single as CompletionRequested;
        expect(requested.request, same(plan.request));
        expect(harness.logic.value, isA<AwaitingAdmissionState>());
        expect(harness.data.transcript.entries, hasLength(1));

        harness.event(const CompletionTextDelta('hello'));
        expect(harness.drain(), [
          isA<SubmissionAccepted>().having(
            (work) => work.entries,
            'entries',
            plan.includedEntries,
          ),
        ]);
        expect(harness.logic.value, isA<AcknowledgingSubmissionState>());
        expect(harness.data.transcript.entries, hasLength(1));
        harness.logic.input(
          const SubmissionAcknowledged(
            0,
            CompletionTextDelta('old'),
            saved: true,
          ),
        );
        expect(harness.drain(), isEmpty);
        harness.logic.input(
          SubmissionAcknowledged(
            requested.completionId,
            const CompletionTextDelta('hello'),
            saved: true,
          ),
        );
        expect(harness.drain(), [
          isA<AgentTextDelta>().having((event) => event.text, 'text', 'hello'),
        ]);
        expect(harness.data.transcript.entries, hasLength(1));
        expect(harness.logic.value.runtimeType, StreamingState);
      });

      test('retries only required content when the candidate is too large', () {
        final plan = planWithExtraEntry();
        final harness = _Harness.awaitingAdmission(plan: plan)
          ..event(
            const CompletionFailed(
              CompletionFailure(
                kind: CompletionFailureKind.contextLengthExceeded,
                message: 'full',
              ),
            ),
          );

        final retry = harness.drain().single as CompletionRequested;
        expect(retry.completionId, 2);
        expect(retry.request, same(plan.requiredRequest));
        expect(harness.logic.value, isA<AwaitingAdmissionState>());

        harness.event(const CompletionTextDelta('hello'));
        expect(harness.drain(), [isA<AgentTextDelta>()]);
        expect(harness.data.transcript.entries, hasLength(1));
      });

      test('a cancelled plan ends the turn without opening a stream', () {
        final harness = _Harness()
          ..logic.input(const StepRequested())
          ..drain()
          ..logic.input(const SubmissionPlanned(SubmissionPlanningCancelled()));

        expect(harness.drain(), [isA<AgentCancelled>()]);
        expect(harness.logic.value, isA<CancelledState>());
      });

      test('a preparation failure ends the turn without opening a stream', () {
        final harness = _Harness()
          ..logic.input(const StepRequested())
          ..drain()
          ..logic.input(const SubmissionPreparationFailed());

        final failed = harness.drain().single as AgentFailed;
        expect(failed.reason, AgentRunFailureReason.loopFailed);
        expect(harness.logic.value, isA<FailedState>());
      });
    });

    test('reports what a step cost when the provider says', () {
      final harness = _Harness.awaitingAdmission()..event(_usageEvent);
      final unpriced = harness.drain();
      harness.event(
        const CompletionUsageReported(
          promptTokens: 40,
          completionTokens: 20,
          cost: 0.03,
        ),
      );
      final priced = harness.drain();

      expect(unpriced.whereType<SpendReported>(), isEmpty);
      expect(priced.whereType<SpendReported>().single.cost, 0.03);
    });

    test('streams a plain text step to completion', () {
      withClock(Clock.fixed(_fixedNow), () {
        final harness = _Harness()..logic.input(const StepRequested());

        final started = harness.drain();
        expect(started, hasLength(3));
        expect(
          started[0],
          isA<AgentStarted>()
              .having((event) => event.agent, 'agent', primaryHandle)
              .having((event) => event.timestamp, 'timestamp', _fixedNow)
              .having(
                (event) => event.transcript.entries,
                'entries',
                hasLength(1),
              ),
        );
        final stepStarted = started[1] as AgentStepStarted;
        final planning = started[2] as PlanSubmission;
        expect(planning.stepId, stepStarted.entryId);
        expect(planning.request.model, 'test/model');
        expect(planning.request.messages, hasLength(2));
        expect(harness.logic.value, isA<PlanningSubmissionState>());

        final plan = _submissionPlan();
        harness.logic.input(SubmissionPlanned(plan));

        final requested = harness.drain().single as CompletionRequested;
        expect(requested.completionId, 1);
        expect(requested.request, same(plan.request));
        expect(harness.logic.value, isA<AwaitingAdmissionState>());

        harness
          ..event(const CompletionTextDelta('Hel'))
          ..event(const CompletionTextDelta(''))
          ..event(const CompletionTextDelta('lo'));
        expect(harness.logic.value.runtimeType, StreamingState);
        final deltas = harness.drain();
        expect(deltas, hasLength(2));
        final first = deltas[0] as AgentTextDelta;
        final second = deltas[1] as AgentTextDelta;
        expect(first.entryId, stepStarted.entryId);
        expect(first.text, 'Hel');
        expect(second.blockId, first.blockId);
        expect(second.text, 'lo');

        harness.event(_usageEvent);
        final usage = harness.drain();
        expect(usage, hasLength(2));
        expect(
          usage[0],
          isA<AgentTelemetryUpdated>()
              .having(
                (event) => event.telemetry.compactAtLimit,
                'compactAt',
                50,
              )
              .having(
                (event) => event.telemetry.generatedTokens,
                'generated',
                20,
              ),
        );
        expect(
          usage[1],
          isA<UsageChanged>().having(
            (work) => work.usage,
            'usage',
            const AgentUsage(promptTokens: 40, completionTokens: 20),
          ),
        );

        harness.event(
          const CompletionFinished(CompletionStopReason.stop),
        );
        expect(harness.drain(), isEmpty);
        expect(harness.logic.value, isA<StreamingState>());

        harness.streamEnded();
        final completed = harness.drain();
        expect(completed, hasLength(1));
        final done = completed.single as AgentCompleted;
        expect(done.report, 'Hello');
        expect(done.transcript.revision, 1);
        expect(done.transcript.entries, hasLength(2));
        final entry = done.transcript.entries.last;
        expect(entry.id, stepStarted.entryId);
        expect(entry.role, Role.assistant);
        final block = entry.blocks.single as TranscriptParagraphBlock;
        expect(block.id, first.blockId);
        expect(block.text, 'Hello');
        expect(block.stat!.startedAt, _fixedNow);
        expect(block.stat!.tokenCount, 20);
        expect(harness.logic.value, isA<CompletedState>());
        expect(harness.data.report, 'Hello');
      });
    });

    test('shares the tokens a step decoded among its blocks by how much '
        'output each holds', () {
      final harness = _Harness.awaitingAdmission()
        ..event(const CompletionReasoningDelta('Let me think it over'))
        ..event(const CompletionTextDelta('Echoing'))
        ..event(const CompletionTextDelta(' it now'))
        ..event(
          const CompletionToolCallEmitted(
            CompletionToolCall(
              id: 'call_a',
              name: 'echo',
              rawArguments: '{}',
            ),
          ),
        )
        ..event(
          const CompletionUsageReported(promptTokens: 40, completionTokens: 20),
        )
        ..event(
          const CompletionFinished(CompletionStopReason.toolCalls),
        )
        ..drain()
        ..streamEnded();

      final entry = harness
          .drain()
          .whereType<AgentToolsRequested>()
          .single
          .entry;
      final tokens = [for (final block in entry.blocks) block.stat!.tokenCount];
      expect(tokens, [10, 7, 3]);
    });

    test('reports how far the provider has read the prompt', () {
      final harness = _Harness.awaitingAdmission()
        ..event(const CompletionPrefillProgressed(total: 40, processed: 25));

      expect(harness.drain(), [
        isA<AgentPrefillProgress>()
            .having((event) => event.agent, 'agent', primaryHandle)
            .having((event) => event.completed, 'completed', 25)
            .having((event) => event.total, 'total', 40),
      ]);
    });

    test('gives every block the tokens the provider counted for it', () {
      final harness = _Harness.awaitingAdmission()
        ..event(const CompletionReasoningDelta('Let me think', tokens: 4))
        ..event(const CompletionTextDelta('Echoing', tokens: 2))
        ..event(const CompletionTextDelta(' it now', tokens: 3))
        ..event(
          const CompletionToolCallEmitted(
            CompletionToolCall(
              id: 'call_a',
              name: 'echo',
              rawArguments: '{}',
            ),
            tokens: 6,
          ),
        )
        ..event(
          const CompletionUsageReported(
            promptTokens: 40,
            completionTokens: 20,
            reasoningTokens: 9,
          ),
        )
        ..event(
          const CompletionFinished(CompletionStopReason.toolCalls),
        )
        ..drain()
        ..streamEnded();

      final entry = harness
          .drain()
          .whereType<AgentToolsRequested>()
          .single
          .entry;
      expect(
        [for (final block in entry.blocks) block.stat!.tokenCount],
        [4, 5, 6],
      );
    });

    group('when the provider counts reasoning tokens', () {
      List<int?> sharedTokens({
        required int reasoningTokens,
        bool streamsReasoning = true,
      }) {
        final harness = _Harness.awaitingAdmission();
        if (streamsReasoning) {
          harness.event(const CompletionReasoningDelta('Let me think it over'));
        }
        harness
          ..event(const CompletionTextDelta('Echoing it now'))
          ..event(
            const CompletionToolCallEmitted(
              CompletionToolCall(
                id: 'call_a',
                name: 'echo',
                rawArguments: '{}',
              ),
            ),
          )
          ..event(
            CompletionUsageReported(
              promptTokens: 40,
              completionTokens: 20,
              reasoningTokens: reasoningTokens,
            ),
          )
          ..event(
            const CompletionFinished(CompletionStopReason.toolCalls),
          )
          ..drain()
          ..streamEnded();
        final entry = harness
            .drain()
            .whereType<AgentToolsRequested>()
            .single
            .entry;
        return [for (final block in entry.blocks) block.stat!.tokenCount];
      }

      test('gives reasoning exactly those and the rest what is left', () {
        expect(sharedTokens(reasoningTokens: 12), [12, 5, 3]);
      });

      test('leaves reasoning it never streamed off every block', () {
        expect(
          sharedTokens(reasoningTokens: 10, streamsReasoning: false),
          [7, 3],
        );
      });

      test('shares by length when it counts none', () {
        expect(sharedTokens(reasoningTokens: 0), [10, 7, 3]);
      });
    });

    test('times a tool call from where the block before it ended', () {
      var now = _fixedNow;
      withClock(Clock(() => now), () {
        final harness = _Harness.awaitingAdmission();
        now = now.add(const Duration(seconds: 1));
        harness.event(const CompletionTextDelta('Echoing'));
        now = now.add(const Duration(seconds: 2));
        harness
          ..event(
            const CompletionToolCallEmitted(
              CompletionToolCall(
                id: 'call_a',
                name: 'echo',
                rawArguments: '{}',
              ),
            ),
          )
          ..event(
            const CompletionFinished(CompletionStopReason.toolCalls),
          )
          ..drain()
          ..streamEnded();

        final entry = harness
            .drain()
            .whereType<AgentToolsRequested>()
            .single
            .entry;

        expect(
          entry.blocks[1].stat,
          BlockStat(
            startedAt: _fixedNow.add(const Duration(seconds: 1)),
            endedAt: _fixedNow.add(const Duration(seconds: 3)),
          ),
        );
      });
    });

    // A block's first chunk is decoded after the block before it ends, so
    // its time on the clock starts there rather than when the chunk lands.
    test('times a block from where the block before it ended', () {
      var now = _fixedNow;
      withClock(Clock(() => now), () {
        final harness = _Harness.awaitingAdmission();
        now = now.add(const Duration(seconds: 1));
        harness.event(const CompletionReasoningDelta('Let me think it over'));
        now = now.add(const Duration(seconds: 2));
        harness.event(const CompletionTextDelta('Echoing'));
        now = now.add(const Duration(milliseconds: 10));
        harness
          ..event(const CompletionTextDelta(' it now'))
          ..event(
            const CompletionUsageReported(
              promptTokens: 40,
              completionTokens: 20,
            ),
          )
          ..event(const CompletionFinished(CompletionStopReason.stop))
          ..drain()
          ..streamEnded();

        final entry = harness
            .drain()
            .whereType<AgentCompleted>()
            .single
            .transcript
            .entries
            .last;
        final reasoning = entry.blocks[0].stat!;
        final answer = entry.blocks[1].stat!;

        expect(answer.startedAt, reasoning.endedAt);
        expect(answer.elapsedMs, 2010);
      });
    });

    test('never exposes any calls from an incomplete or ambiguous group', () {
      const first = CompletionToolCallEmitted(
        CompletionToolCall(id: 'a', name: 'echo', rawArguments: '{}'),
      );
      const finish = CompletionFinished(CompletionStopReason.toolCalls);
      for (final tail in const <List<CompletionEvent>>[
        [],
        [CompletionFinished(CompletionStopReason.length)],
        [CompletionFinished(CompletionStopReason.stop)],
        [finish, first],
        [first, finish],
        [CompletionToolCallStarted(name: 'other'), finish],
        [
          CompletionToolCallEmitted(
            CompletionToolCall(id: 'b', name: 'echo', rawArguments: '{"x":'),
          ),
          finish,
        ],
        [
          CompletionToolCallEmitted(
            CompletionToolCall(id: 'b', name: 'echo', rawArguments: '[]'),
          ),
          finish,
        ],
        [
          CompletionToolCallEmitted(
            CompletionToolCall(id: 'b', name: 'other', rawArguments: '{}'),
          ),
          finish,
        ],
      ]) {
        final harness = _Harness.awaitingAdmission()..event(first);
        tail.forEach(harness.event);
        harness.streamEnded();
        final outputs = harness.drain();
        expect(
          outputs.whereType<AgentToolCallEmitted>(),
          isEmpty,
          reason: '$tail',
        );
        expect(outputs.whereType<AgentToolsRequested>(), isEmpty);
        expect(outputs.last, isA<AgentFailed>());
        expect(harness.data.transcript.entries, hasLength(1));
      }
    });

    test('announces a tool call before it lands', () {
      final harness = _Harness.awaitingAdmission()
        ..event(const CompletionToolCallStarted(name: 'echo'))
        ..event(
          const CompletionToolCallEmitted(
            CompletionToolCall(
              id: 'call_a',
              name: 'echo',
              rawArguments: '{}',
            ),
          ),
        );

      final outputs = harness.drain();
      expect(outputs, hasLength(1));
      final started = outputs[0] as AgentToolCallStarted;
      expect(started.name, 'echo');
      expect(started.agent, primaryHandle);
      harness
        ..event(const CompletionFinished(CompletionStopReason.toolCalls))
        ..streamEnded();
      expect(harness.drain(), [
        isA<AgentToolCallEmitted>(),
        isA<AgentToolsRequested>(),
      ]);
    });

    test('opens a new block when the delta kind changes', () {
      final harness = _Harness.awaitingAdmission()
        ..event(const CompletionReasoningDelta('think'))
        ..event(const CompletionReasoningDelta(' more'))
        ..event(const CompletionReasoningDelta(''))
        ..event(const CompletionTextDelta('answer'))
        ..event(
          const CompletionToolCallEmitted(
            CompletionToolCall(
              id: 'call_a',
              name: 'echo',
              rawArguments: '{"text":"hi"}',
            ),
          ),
        )
        ..event(const CompletionTextDelta('after'))
        ..event(
          const CompletionFinished(CompletionStopReason.toolCalls),
        )
        ..streamEnded();

      final outputs = harness.drain();
      final reasoning = outputs[0] as AgentReasoningDelta;
      final reasoningAgain = outputs[1] as AgentReasoningDelta;
      final text = outputs[2] as AgentTextDelta;
      final toolCall = outputs[4] as AgentToolCallEmitted;
      final after = outputs[3] as AgentTextDelta;
      final needsTools = outputs[5] as AgentToolsRequested;
      expect(reasoningAgain.blockId, reasoning.blockId);
      expect(text.blockId, isNot(reasoning.blockId));
      expect(after.blockId, isNot(text.blockId));
      expect(toolCall.toolCall, isA<ToolCallDefault>());
      expect(toolCall.toolCall.id, matches(RegExp(r'^[0-9a-f-]{36}_0$')));
      expect(toolCall.toolCall.arguments, {'text': 'hi'});
      expect(needsTools.toolCalls, [toolCall.toolCall]);
      expect(needsTools.entry.blocks.map((block) => block.runtimeType), [
        TranscriptReasoningBlock,
        TranscriptParagraphBlock,
        TranscriptToolCallBlock,
        TranscriptParagraphBlock,
      ]);
      expect(
        (needsTools.entry.blocks[0] as TranscriptReasoningBlock).text,
        'think more',
      );
      expect(harness.logic.value, isA<AwaitingToolsState>());
    });

    test('qualifies a reused wire ID with the new response', () {
      final harness =
          _Harness.awaitingAdmission(
              agentConfig: config(
                tools: [tool('echo')],
              ).copyWith(responseId: 'attempt'),
              entries: [
                userEntry('hi'),
                assistantEntry(
                  toolCalls: const [
                    ToolCallDefault(id: '00zzzz', name: 'echo', arguments: {}),
                    ToolCallDefault(id: 'call_x', name: 'echo', arguments: {}),
                  ],
                ),
              ],
            )
            ..event(
              const CompletionToolCallEmitted(
                CompletionToolCall(
                  id: 'call_x',
                  name: 'echo',
                  rawArguments: '{}',
                ),
              ),
            )
            ..event(const CompletionFinished(CompletionStopReason.toolCalls))
            ..streamEnded();
      final delta = harness.drain().first as AgentToolCallEmitted;
      expect(delta.toolCall.id, 'attempt_0');
    });

    test('continues after tool results and ignores stale stream input', () {
      final harness =
          _Harness.awaitingAdmission(agentConfig: config(tools: [tool('echo')]))
            ..event(
              const CompletionToolCallEmitted(
                CompletionToolCall(
                  id: 'call_a',
                  name: 'echo',
                  rawArguments: '{}',
                ),
              ),
            )
            ..event(
              const CompletionFinished(CompletionStopReason.toolCalls),
            )
            ..streamEnded()
            ..drain()
            ..event(const CompletionTextDelta('late'), completionId: 1)
            ..streamEnded(completionId: 1)
            ..streamErrored(StateError('late'), completionId: 1);
      expect(harness.drain(), isEmpty);
      expect(harness.logic.value, isA<AwaitingToolsState>());

      harness.logic.input(
        ToolResultsSubmitted(
          entries: [
            toolEntry(
              const ToolCallSucceeded(
                callId: 'call_a',
                toolName: 'echo',
                content: 'ok',
              ),
            ),
          ],
        ),
      );

      harness.admit();
      final outputs = harness.drain();
      expect(outputs, hasLength(3));
      final updated = outputs[0] as AgentUpdated;
      expect(updated.transcript.revision, 2);
      expect(updated.transcript.entries, hasLength(3));
      expect(outputs[1], isA<AgentStepStarted>());
      final planning = outputs[2] as PlanSubmission;
      final messages = planning.request.messages;
      expect(messages, hasLength(4));
      expect(messages[2], isA<CompletionAssistantMessage>());
      expect(messages[3], isA<CompletionToolResultMessage>());
      expect(planning.request.tools.single.name, 'echo');

      harness.logic.input(
        SubmissionPlanned(_submissionPlan(request: planning.request)),
      );
      final requested = harness.drain().single as CompletionRequested;
      expect(requested.completionId, 2);

      harness
        ..event(const CompletionTextDelta('stale'), completionId: 1)
        ..streamEnded(completionId: 1)
        ..streamErrored(StateError('stale'), completionId: 1);
      expect(harness.drain(), isEmpty);
      expect(harness.logic.value, isA<AwaitingAdmissionState>());
    });

    test('completes on every non-tool stop reason', () {
      for (final reason in [
        CompletionStopReason.length,
        CompletionStopReason.contentFilter,
        CompletionStopReason.other,
      ]) {
        final harness = _Harness.awaitingAdmission()
          ..event(const CompletionTextDelta('partial'))
          ..drain()
          ..event(CompletionFinished(reason))
          ..streamEnded();

        final completed = harness.drain().single as AgentCompleted;
        expect(completed.report, 'partial', reason: reason.name);
        expect(harness.logic.value, isA<CompletedState>());
      }
    });

    test('fails when the stream ends without a completion', () {
      final harness = _Harness.awaitingAdmission()
        ..event(const CompletionTextDelta('partial'))
        ..drain()
        ..streamEnded();

      final failed = harness.drain().single as AgentFailed;
      expect(failed.reason, AgentRunFailureReason.loopFailed);
      expect(failed.message, 'stream ended without a completion');
      expect(harness.logic.value, isA<FailedState>());
      expect(harness.data.transcript.entries, hasLength(1));
    });

    test('fails when the client reports a failure', () {
      final harness = _Harness.awaitingAdmission()
        ..event(
          const CompletionFailed(
            CompletionFailure(
              kind: CompletionFailureKind.network,
              message: 'offline',
            ),
          ),
        )
        ..streamEnded();

      final failed = harness.drain().single as AgentFailed;
      expect(failed.message, 'network: offline');
      expect(harness.logic.value, isA<FailedState>());
    });

    test('fails when the stream errors', () {
      final harness = _Harness.awaitingAdmission()
        ..streamErrored(StateError('boom'));

      final failed = harness.drain().single as AgentFailed;
      expect(failed.message, 'Bad state: boom');
    });

    group('follow-up messages', () {
      const toolCall = CompletionToolCall(
        id: 'call_a',
        name: 'echo',
        rawArguments: '{}',
      );
      const answered = ToolCallSucceeded(
        callId: 'call_a',
        toolName: 'echo',
        content: 'ok',
      );

      test('land after the tool results, before the next request', () {
        final harness =
            _Harness.awaitingAdmission(
                agentConfig: config(tools: [tool('echo')]),
              )
              ..event(const CompletionToolCallEmitted(toolCall))
              ..event(const CompletionFinished(CompletionStopReason.toolCalls))
              ..streamEnded()
              ..drain()
              ..logic.input(
                ToolResultsSubmitted(
                  entries: [toolEntry(answered)],
                ),
              )
              ..admit([userEntry('also')]);
        final outputs = harness.drain();
        expect(outputs, hasLength(4));
        final afterTools = outputs[0] as AgentUpdated;
        expect(afterTools.transcript.entries, hasLength(3));
        final afterFollowUps = outputs[1] as AgentUpdated;
        expect(afterFollowUps.transcript.entries, hasLength(4));
        expect(afterFollowUps.transcript.entries.last.role, Role.user);
        expect(outputs[2], isA<AgentStepStarted>());
        final planning = outputs[3] as PlanSubmission;
        final messages = planning.request.messages;
        expect(messages, hasLength(5));
        expect(messages[3], isA<CompletionToolResultMessage>());
        expect((messages[4] as CompletionUserMessage).text, 'also');
      });

      test('wait out a fold and land after the checkpoint', () {
        final harness =
            _Harness.awaitingAdmission(
                agentConfig: config(tools: [tool('echo')]),
                entries: [
                  userEntry('hi'),
                  assistantEntry(text: 'yo'),
                  userEntry('more'),
                ],
              )
              ..event(const CompletionToolCallEmitted(toolCall))
              ..event(
                const CompletionUsageReported(
                  promptTokens: 45,
                  completionTokens: 10,
                ),
              )
              ..event(const CompletionFinished(CompletionStopReason.toolCalls))
              ..streamEnded()
              ..drain()
              ..logic.input(
                ToolResultsSubmitted(
                  entries: [toolEntry(answered)],
                ),
              );

        final before = harness.drain();
        expect(before.whereType<AdmitStep>(), isEmpty);
        expect(before.last, isA<AgentNeedsCompactionPrompt>());
        expect(harness.data.transcript.entries.last.role, Role.tool);

        harness.logic.input(
          const CompactionPromptSubmitted(content: compactionContent),
        );
        final summaryRequest = harness
            .drain()
            .whereType<CompletionRequested>()
            .single;
        expect(
          summaryRequest.request.messages
              .whereType<CompletionUserMessage>()
              .map((message) => message.text),
          everyElement(isNot(contains('also'))),
        );

        harness
          ..event(const CompletionTextDelta(' folded'))
          ..event(
            const CompletionUsageReported(
              promptTokens: 30,
              completionTokens: 8,
            ),
          )
          ..event(const CompletionFinished(CompletionStopReason.stop))
          ..streamEnded();
        expect(harness.drain().last, isA<AgentCheckpointRequested>());
        expect(harness.data.transcript.entries.last.role, Role.system);

        harness.logic.input(
          const CheckpointAcknowledged(),
        );
        expect(harness.logic.value, isA<AdmittingStepState>());
        harness.logic.input(
          StepAdmissionResolved(
            TranscriptEntryId.v7(),
            StepAdmitted([userEntry('wrong step')]),
          ),
        );
        expect(harness.logic.value, isA<AdmittingStepState>());
        harness.admit([userEntry('also')]);
        final stepped = harness.drain();
        expect(stepped, hasLength(3));
        final landed = stepped[0] as AgentUpdated;
        final entries = landed.transcript.entries;
        expect(entries[entries.length - 2].role, Role.system);
        expect(entries.last.role, Role.user);
        expect(stepped[1], isA<AgentStepStarted>());
        expect(stepped[2], isA<PlanSubmission>());

        expect(harness.logic.value, isA<PlanningSubmissionState>());
      });
    });

    group('interrupt', () {
      const toolCall = CompletionToolCall(
        id: 'call_a',
        name: 'echo',
        rawArguments: '{}',
      );

      test('mid-stream keeps text and discards unsealed calls', () {
        final harness =
            _Harness.awaitingAdmission(
                agentConfig: config(tools: [tool('echo')]),
              )
              ..event(const CompletionTextDelta('part'))
              ..event(const CompletionToolCallEmitted(toolCall))
              ..event(const CompletionToolCallStarted(name: 'echo'))
              ..drain()
              ..logic.input(const InterruptRequested());

        final paused = harness.drain().single as AgentCheckpointRequested;
        expect(paused.entry!.blocks.map((block) => block.runtimeType), [
          TranscriptParagraphBlock,
        ]);
        expect(harness.data.step, isNull);
        expect(harness.data.transcript.entries, hasLength(2));
        expect(harness.logic.value, isA<AwaitingCheckpointState>());
      });

      test('before admission pauses with nothing to answer', () {
        final harness = _Harness.awaitingAdmission()
          ..logic.input(const InterruptRequested());

        final paused = harness.drain().single as AgentCheckpointRequested;
        expect(paused.entry, isNull);
        expect(harness.data.transcript.entries, hasLength(1));
        expect(harness.logic.value, isA<AwaitingCheckpointState>());
      });

      test('resumes with only follow-up messages', () {
        final harness = _Harness.awaitingAdmission()
          ..event(const CompletionTextDelta('part'))
          ..logic.input(const InterruptRequested())
          ..drain()
          ..logic.input(
            const CheckpointAcknowledged(),
          )
          ..admit([userEntry('now')]);
        final outputs = harness.drain();
        expect(outputs, hasLength(3));
        final planning = outputs[2] as PlanSubmission;
        final messages = planning.request.messages;
        expect(
          messages[messages.length - 2],
          isA<CompletionAssistantMessage>(),
        );
        expect((messages.last as CompletionUserMessage).text, 'now');

        harness.logic.input(
          SubmissionPlanned(_submissionPlan(request: planning.request)),
        );
        final requested = harness.drain().single as CompletionRequested;
        expect(requested.completionId, 2);
        expect(harness.logic.value, isA<AwaitingAdmissionState>());
      });

      test('can still be cancelled afterwards', () {
        final harness = _Harness.awaitingAdmission()
          ..event(const CompletionTextDelta('part'))
          ..logic.input(const InterruptRequested())
          ..drain()
          ..logic.input(const CancelRequested());

        final cancelled = harness.drain().single as AgentCancelled;
        expect(cancelled.transcript.entries, hasLength(2));
        expect(harness.logic.value, isA<CancelledState>());
      });
    });

    group('cancel', () {
      test('before the first step reports the original transcript', () {
        final harness = _Harness()..logic.input(const CancelRequested());

        final cancelled = harness.drain().single as AgentCancelled;
        expect(cancelled.transcript.entries, hasLength(1));
        expect(harness.logic.value, isA<CancelledState>());
      });

      test('mid-stream keeps partial content', () {
        final harness = _Harness.awaitingAdmission()
          ..event(const CompletionTextDelta('part'))
          ..drain()
          ..logic.input(const CancelRequested());

        final cancelled = harness.drain().single as AgentCancelled;
        expect(cancelled.transcript.entries, hasLength(2));
        expect(harness.data.step, isNull);
      });

      test('before admission adds nothing', () {
        final harness = _Harness.awaitingAdmission()
          ..logic.input(const CancelRequested());

        final cancelled = harness.drain().single as AgentCancelled;
        expect(cancelled.transcript.entries, hasLength(1));
      });

      test('while waiting for tools keeps the tool call entry', () {
        final harness = _Harness.awaitingAdmission()
          ..event(
            const CompletionToolCallEmitted(
              CompletionToolCall(
                id: 'a',
                name: 'echo',
                rawArguments: '{}',
              ),
            ),
          )
          ..event(
            const CompletionFinished(CompletionStopReason.toolCalls),
          )
          ..streamEnded()
          ..drain()
          ..logic.input(const CancelRequested());

        final cancelled = harness.drain().single as AgentCancelled;
        expect(cancelled.transcript.entries, hasLength(2));
      });

      test('while compacting drops the compaction', () {
        final harness =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..drain()
              ..logic.input(const CancelRequested());

        expect(harness.drain().single, isA<AgentCancelled>());
        expect(harness.data.compaction, isNull);
        expect(harness.logic.value, isA<CancelledState>());
      });

      test('in a terminal state does nothing', () {
        final harness = _Harness.awaitingAdmission()
          ..streamText('done')
          ..drain()
          ..logic.input(const CancelRequested());

        expect(harness.drain(), isEmpty);
        expect(harness.logic.value, isA<CompletedState>());
      });
    });

    group('compaction', () {
      List<TranscriptEntry> exchange(List<String> ids) => [
        assistantEntry(
          toolCalls: [
            for (final id in ids)
              ToolCallDefault(id: id, name: 'read', arguments: const {}),
          ],
        ),
        for (final id in ids)
          toolEntry(
            ToolCallSucceeded(
              callId: id,
              toolName: 'read',
              content: 'page $id',
            ),
          ),
      ];

      for (final goal in TurnGoal.values) {
        test('hosted $goal folds only eligible batches once', () {
          final harness =
              _Harness(
                  goal: goal,
                  usage: const AgentUsage(
                    promptTokens: 90,
                    completionTokens: 10,
                  ),
                  entries: [
                    userEntry('read'),
                    ...exchange(['old']),
                    ...exchange(['left', 'right']),
                  ],
                )
                ..logic.input(const StepRequested())
                ..logic.input(
                  const CompactionPromptSubmitted(content: compactionContent),
                );
          final summary = harness
              .drain()
              .whereType<CompletionRequested>()
              .single;
          final material =
              (summary.request.messages.last as CompletionUserMessage).text;
          expect(material, contains('page old'));
          for (final page in ['left', 'right']) {
            expect(material.contains('page $page'), goal == TurnGoal.compact);
          }
          harness
            ..streamText(
              'memory',
              usage: const CompletionUsageReported(
                promptTokens: 10,
                completionTokens: 60,
              ),
            )
            ..drain()
            ..logic.input(const CheckpointAcknowledged());
          if (goal == TurnGoal.compact) {
            expect(harness.data.transcript.activeWindow, hasLength(1));
            expect(harness.logic.value, isA<CompletedState>());
            return;
          }
          expect(harness.logic.value, isA<AdmittingStepState>());
          harness.admit();
          final request = harness
              .drain()
              .whereType<PlanSubmission>()
              .single
              .request;
          final messages = request.messages;
          final calls = messages
              .whereType<CompletionAssistantMessage>()
              .single
              .toolCalls;
          expect(calls.map((call) => call.id), ['left', 'right']);
          expect(
            messages.whereType<CompletionToolResultMessage>().map(
              (e) => e.toolCallId,
            ),
            ['left', 'right'],
          );
        });
      }

      test('folds the window into a summary checkpoint before stepping', () {
        withClock(Clock.fixed(_fixedNow), () {
          final harness = _Harness(
            entries: [
              userEntry('hi'),
              assistantEntry(text: 'yo'),
              userEntry('more'),
            ],
            agentConfig: config(compactionReasoningMode: 'low'),
            usage: const AgentUsage(promptTokens: 40, completionTokens: 20),
          )..logic.input(const StepRequested());

          final gated = harness.drain();
          expect(gated, hasLength(3));
          expect(gated[0], isA<AgentStarted>());
          expect(
            gated[1],
            isA<AgentCompactionStarted>()
                .having((event) => event.tokensBefore, 'tokensBefore', 60)
                .having((event) => event.compactAt, 'compactAt', 50)
                .having((event) => event.contextSize, 'contextSize', 100),
          );
          expect(gated[2], isA<AgentNeedsCompactionPrompt>());
          expect(harness.logic.value, isA<AwaitingCompactionPromptState>());

          harness.logic.input(
            const CompactionPromptSubmitted(content: compactionContent),
          );
          final summarizing = harness.drain();
          expect(summarizing, hasLength(2));
          expect(
            summarizing[0],
            isA<AgentSummaryDelta>().having(
              (event) => event.text,
              'text',
              'Summary:',
            ),
          );
          final requested = summarizing[1] as CompletionRequested;
          expect(requested.completionId, 1);
          expect(requested.request.messages, hasLength(2));
          expect(
            requested.request.reasoning,
            const CompletionReasoningEffort(CompletionEffort.low),
          );
          expect(requested.request.sampling.maxOutputTokens, 256);
          expect(harness.logic.value, isA<SummarizingState>());

          harness
            ..event(
              const CompletionPrefillProgressed(total: 30, processed: 18),
            )
            ..event(const CompletionTextDelta(' user said hi'))
            ..event(const CompletionTextDelta(''))
            ..event(const CompletionReasoningDelta('thinking'))
            ..event(const CompletionReasoningDelta(''))
            ..event(
              const CompletionToolCallEmitted(
                CompletionToolCall(
                  id: 'x',
                  name: 'echo',
                  rawArguments: '{}',
                ),
              ),
            )
            ..event(
              const CompletionUsageReported(
                promptTokens: 30,
                completionTokens: 12,
              ),
            )
            ..event(
              const CompletionFinished(CompletionStopReason.stop),
            );
          final streamed = harness.drain();
          expect(streamed, hasLength(3));
          expect(
            streamed[0],
            isA<AgentPrefillProgress>()
                .having((event) => event.completed, 'completed', 18)
                .having((event) => event.total, 'total', 30),
          );
          expect(
            streamed[1],
            isA<AgentSummaryDelta>().having(
              (event) => event.text,
              'text',
              ' user said hi',
            ),
          );
          expect(
            streamed[2],
            isA<AgentSummaryReasoningDelta>().having(
              (event) => event.text,
              'text',
              'thinking',
            ),
          );

          harness.streamEnded();
          final folded = harness.drain();
          expect(folded, hasLength(4));
          final completed = folded[0] as AgentCompactionCompleted;
          final outcome = completed.outcome as AgentCompactionSucceeded;
          expect(outcome.summary, 'Summary: user said hi');
          expect(outcome.tokensAfter, 12);
          expect(
            folded[1],
            isA<UsageChanged>().having(
              (work) => work.usage,
              'usage',
              const AgentUsage(promptTokens: 12, completionTokens: 0),
            ),
          );
          final updated = folded[2] as AgentUpdated;
          expect(updated.transcript.entries, hasLength(4));
          final checkpoint = updated.transcript.entries.last;
          expect(checkpoint.role, Role.system);
          expect(
            (checkpoint.blocks.single as TranscriptSummaryBlock).text,
            'Summary: user said hi',
          );
          expect(
            folded[3],
            isA<AgentCheckpointRequested>().having(
              (event) => event.stepId,
              'step',
              checkpoint.id,
            ),
          );
          expect(harness.logic.value, isA<AwaitingCheckpointState>());
          expect(harness.data.compaction, isNull);

          harness.logic.input(
            const CheckpointAcknowledged(),
          );
          harness.admit();
          final stepped = harness.drain();
          expect(stepped, hasLength(2));
          expect(stepped[0], isA<AgentStepStarted>());
          final step = stepped[1] as PlanSubmission;
          expect(step.request.messages, hasLength(2));
          expect(
            (step.request.messages[1] as CompletionUserMessage).text,
            contains('Summary: user said hi'),
          );
          harness.logic.input(
            SubmissionPlanned(_submissionPlan(request: step.request)),
          );
          final resumed = harness.drain().single as CompletionRequested;
          expect(resumed.completionId, 2);
          expect(harness.logic.value, isA<AwaitingAdmissionState>());
        });
      });

      test('is checked again after tool results', () {
        final harness = _Harness.awaitingAdmission()
          ..event(
            const CompletionToolCallEmitted(
              CompletionToolCall(
                id: 'a',
                name: 'echo',
                rawArguments: '{}',
              ),
            ),
          )
          ..event(
            const CompletionUsageReported(
              promptTokens: 45,
              completionTokens: 10,
            ),
          )
          ..event(
            const CompletionFinished(CompletionStopReason.toolCalls),
          )
          ..streamEnded()
          ..drain()
          ..logic.input(
            ToolResultsSubmitted(
              entries: [
                toolEntry(
                  const ToolCallSucceeded(
                    callId: 'a',
                    toolName: 'echo',
                    content: 'ok',
                  ),
                ),
              ],
            ),
          );

        final outputs = harness.drain();
        expect(outputs[0], isA<AgentUpdated>());
        expect(outputs[1], isA<AgentCompactionStarted>());
        expect(outputs[2], isA<AgentNeedsCompactionPrompt>());
        expect(harness.logic.value, isA<AwaitingCompactionPromptState>());
      });

      test('is skipped when nothing after the checkpoint can fold', () {
        final harness = _Harness(
          entries: [userEntry('old'), summaryEntry('Earlier.')],
          usage: const AgentUsage(promptTokens: 90, completionTokens: 20),
        )..logic.input(const StepRequested());

        final outputs = harness.drain();
        expect(outputs[1], isA<AgentStepStarted>());
        expect(outputs[2], isA<PlanSubmission>());
        expect(harness.logic.value, isA<PlanningSubmissionState>());
      });

      test('strips a prefill the model echoed back', () {
        final harness =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(content: compactionContent),
              )
              ..drain()
              ..event(const CompletionTextDelta('Summary: echoed'))
              ..event(
                const CompletionFinished(CompletionStopReason.stop),
              )
              ..streamEnded();

        final completed = harness
            .drain()
            .whereType<AgentCompactionCompleted>()
            .single;
        expect(
          (completed.outcome as AgentCompactionSucceeded).summary,
          'Summary: echoed',
        );
      });

      test('falls back to the prior summary when nothing was produced', () {
        final harness =
            _Harness(
                entries: [
                  summaryEntry('Earlier.'),
                  userEntry('hi'),
                  assistantEntry(text: 'yo'),
                ],
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(content: compactionContent),
              )
              ..drain()
              ..event(const CompletionTextDelta('   '))
              ..event(
                const CompletionFinished(CompletionStopReason.stop),
              )
              ..streamEnded();

        final completed = harness
            .drain()
            .whereType<AgentCompactionCompleted>()
            .single;
        final outcome = completed.outcome as AgentCompactionSucceeded;
        expect(outcome.summary, 'Earlier.');
        expect(outcome.tokensAfter, 0);
        expect(harness.data.transcript.lastCheckpoint, 3);
      });

      test('falls back to a placeholder without a prior summary', () {
        final harness =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(
                  content: CompactionPromptContent(
                    instruction: 'i',
                    prefill: '',
                    format: 'f',
                  ),
                ),
              )
              ..drain()
              ..event(
                const CompletionFinished(CompletionStopReason.stop),
              )
              ..streamEnded();

        final completed = harness.drain().first as AgentCompactionCompleted;
        expect(
          (completed.outcome as AgentCompactionSucceeded).summary,
          '[no summary produced]',
        );
      });

      test('fails when the summarizer reports a failure', () {
        final harness =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(content: compactionContent),
              )
              ..drain()
              ..event(
                const CompletionFailed(
                  CompletionFailure(
                    kind: CompletionFailureKind.auth,
                    message: 'nope',
                  ),
                ),
              );

        final outputs = harness.drain();
        expect(outputs, hasLength(2));
        final completed = outputs[0] as AgentCompactionCompleted;
        final outcome = completed.outcome as AgentCompactionFailed;
        expect(outcome.reason, 'sampleFailed');
        expect(outcome.message, 'auth: nope');
        final failed = outputs[1] as AgentFailed;
        expect(failed.reason, AgentRunFailureReason.compactionFailed);
        expect(failed.message, 'auth: nope');
        expect(harness.data.compaction, isNull);
        expect(harness.logic.value, isA<FailedState>());
      });

      test('fails when the summary stream errors or ends early', () {
        final errored =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(content: compactionContent),
              )
              ..drain()
              ..streamErrored(StateError('boom'));
        expect(
          (errored.drain()[1] as AgentFailed).message,
          'Bad state: boom',
        );

        final early =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(content: compactionContent),
              )
              ..drain()
              ..streamEnded();
        expect(
          (early.drain()[1] as AgentFailed).message,
          'summary stream ended without a completion',
        );
      });

      test('ignores stale stream input while summarizing', () {
        final harness =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(content: compactionContent),
              )
              ..drain()
              ..event(const CompletionTextDelta('stale'), completionId: 9)
              ..streamEnded(completionId: 9)
              ..streamErrored(StateError('stale'), completionId: 9);

        expect(harness.drain(), isEmpty);
        expect(harness.logic.value, isA<SummarizingState>());
      });

      test('ignores a tool call the summarizer starts', () {
        final harness =
            _Harness(
                usage: const AgentUsage(
                  promptTokens: 40,
                  completionTokens: 20,
                ),
              )
              ..logic.input(const StepRequested())
              ..logic.input(
                const CompactionPromptSubmitted(content: compactionContent),
              )
              ..drain()
              ..event(const CompletionToolCallStarted(name: 'echo'));

        expect(harness.drain(), isEmpty);
        expect(harness.logic.value, isA<SummarizingState>());
      });
    });
  });

  group('compact goal', () {
    test('folds straight away and completes without stepping', () {
      withClock(Clock.fixed(_fixedNow), () {
        final harness = _Harness(
          entries: [
            userEntry('hi'),
            assistantEntry(text: 'yo'),
            userEntry('more'),
          ],
          agentConfig: config(compactionReasoningMode: 'low'),
          usage: const AgentUsage(promptTokens: 10, completionTokens: 5),
          goal: TurnGoal.compact,
        )..logic.input(const StepRequested());

        final gated = harness.drain();
        expect(gated, hasLength(3));
        expect(gated[0], isA<AgentStarted>());
        expect(
          gated[1],
          isA<AgentCompactionStarted>()
              .having((event) => event.tokensBefore, 'tokensBefore', 15)
              .having((event) => event.compactAt, 'compactAt', 50),
        );
        expect(gated[2], isA<AgentNeedsCompactionPrompt>());
        expect(harness.logic.value, isA<AwaitingCompactionPromptState>());

        harness.logic.input(
          const CompactionPromptSubmitted(content: compactionContent),
        );
        final summarizing = harness.drain();
        expect(summarizing, hasLength(2));
        expect(summarizing[0], isA<AgentSummaryDelta>());
        final requested = summarizing[1] as CompletionRequested;
        expect(requested.completionId, 1);
        expect(
          requested.request.reasoning,
          const CompletionReasoningEffort(CompletionEffort.low),
        );
        expect(harness.logic.value, isA<SummarizingState>());

        harness
          ..event(const CompletionTextDelta(' user said hi'))
          ..event(
            const CompletionUsageReported(
              promptTokens: 30,
              completionTokens: 12,
            ),
          )
          ..event(const CompletionFinished(CompletionStopReason.stop))
          ..drain()
          ..streamEnded();

        final folded = harness.drain();
        expect(folded, hasLength(4));
        final completed = folded[0] as AgentCompactionCompleted;
        final outcome = completed.outcome as AgentCompactionSucceeded;
        expect(outcome.summary, 'Summary: user said hi');
        expect(
          folded[1],
          isA<UsageChanged>().having(
            (work) => work.usage,
            'usage',
            const AgentUsage(promptTokens: 12, completionTokens: 0),
          ),
        );
        final updated = folded[2] as AgentUpdated;
        expect(updated.transcript.entries, hasLength(4));
        expect(updated.transcript.priorSummary, 'Summary: user said hi');
        expect(folded[3], isA<AgentCheckpointRequested>());
        harness.logic.input(const CheckpointAcknowledged());
        expect(
          harness.drain().single,
          isA<AgentCompleted>()
              .having((event) => event.report, 'report', isNull)
              .having(
                (event) => event.transcript.entries,
                'entries',
                hasLength(4),
              ),
        );
        expect(harness.logic.value, isA<CompletedState>());
        expect(harness.data.compaction, isNull);
        expect(harness.data.step, isNull);
      });
    });

    test('folds without any recorded usage', () {
      final harness = _Harness(goal: TurnGoal.compact)
        ..logic.input(const StepRequested());

      final gated = harness.drain();
      expect(
        gated[1],
        isA<AgentCompactionStarted>().having(
          (event) => event.tokensBefore,
          'tokensBefore',
          0,
        ),
      );
      expect(harness.logic.value, isA<AwaitingCompactionPromptState>());
    });

    test('can be cancelled while waiting for the prompt', () {
      final harness = _Harness(goal: TurnGoal.compact)
        ..logic.input(const StepRequested())
        ..drain()
        ..logic.input(const CancelRequested());

      final outputs = harness.drain();
      expect(outputs.single, isA<AgentCancelled>());
      expect(harness.logic.value, isA<CancelledState>());
      expect(harness.data.compaction, isNull);
    });

    test('fails the turn when the summary stream errors', () {
      final harness = _Harness(goal: TurnGoal.compact)
        ..logic.input(const StepRequested())
        ..logic.input(
          const CompactionPromptSubmitted(content: compactionContent),
        )
        ..drain()
        ..streamErrored(StateError('boom'));

      final outputs = harness.drain();
      expect(outputs, hasLength(2));
      expect(
        (outputs[0] as AgentCompactionCompleted).outcome,
        isA<AgentCompactionFailed>(),
      );
      expect(
        outputs[1],
        isA<AgentFailed>().having(
          (event) => event.reason,
          'reason',
          AgentRunFailureReason.compactionFailed,
        ),
      );
      expect(harness.logic.value, isA<FailedState>());
    });
  });

  group('AgentTurnData', () {
    test('needs compaction only when over the limit with foldable entries', () {
      final empty = AgentTurnData(
        handle: primaryHandle,
        config: config(),
        goal: TurnGoal.respond,
        transcript: transcriptOf([]),
        modelId: 'm',
        contextWindow: 10,
        summaryMaxOutputTokens: 1,
        usage: const AgentUsage(promptTokens: 5, completionTokens: 0),
      );
      expect(empty.needsCompaction, isFalse);

      final plain = AgentTurnData(
        handle: primaryHandle,
        config: config(),
        goal: TurnGoal.respond,
        transcript: transcriptOf([userEntry('hi')]),
        modelId: 'm',
        contextWindow: 10,
        summaryMaxOutputTokens: 1,
        usage: const AgentUsage(promptTokens: 5, completionTokens: 0),
      );
      expect(plain.needsCompaction, isTrue);
    });

    test('AgentUsage compares by value', () {
      const usage = AgentUsage(promptTokens: 1, completionTokens: 2);

      expect(usage.total, 3);
      expect(usage, const AgentUsage(promptTokens: 1, completionTokens: 2));
      expect(
        usage.hashCode,
        const AgentUsage(promptTokens: 1, completionTokens: 2).hashCode,
      );
      expect(
        usage,
        isNot(const AgentUsage(promptTokens: 2, completionTokens: 1)),
      );
      expect(usage.toString(), 'AgentUsage(prompt: 1, completion: 2)');
    });
  });
}
