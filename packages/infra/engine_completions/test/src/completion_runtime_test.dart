import 'dart:typed_data';

import 'package:engine_completions/engine_completions.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_scheduler/engine_scheduler.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

final class _MockAllocator extends Mock implements Allocator {}

final class _MockScheduler extends Mock implements SequenceScheduler {}

final class _MockTokenizer extends Mock implements Detokenizer {}

const _sampling = EngineSampling();
const _lease = PrimaryLease(sequence: Sequence(id: 1), fullLimit: 256);

void main() {
  late _MockAllocator allocator;
  late _MockScheduler scheduler;
  late _MockTokenizer tokenizer;
  late ScheduledEngineCompletionRuntime runtime;

  setUpAll(() {
    registerFallbackValue(const TokenizeRequest(text: ''));
    registerFallbackValue(_lease);
    registerFallbackValue(_sampling);
  });

  setUp(() {
    allocator = _MockAllocator();
    when(() => allocator.account(any())).thenReturn(LeaseAccount());
    when(() => allocator.owns(any())).thenReturn(true);
    when(() => allocator.reservePrompt(any(), any())).thenReturn(true);
    scheduler = _MockScheduler();
    tokenizer = _MockTokenizer();
    when(() => allocator.contextSize).thenReturn(256);
    when(() => allocator.maxSequences).thenReturn(2);
    when(
      () => allocator.reservePrimary(sampling: any(named: 'sampling')),
    ).thenReturn(const ReservePrimarySucceeded(_lease));
    when(() => allocator.effectiveLimitFor(any())).thenReturn(256);
    when(
      () => tokenizer.tokenize(any()),
    ).thenReturn(TokenizeSucceeded(Int64List(8)));
    runtime = ScheduledEngineCompletionRuntime(
      allocator: allocator,
      scheduler: scheduler,
      tokenizer: tokenizer,
      profile: ModelProfiles.qwen3,
      defaultSampling: _sampling,
    );
  });

  const request = EngineCompletionRequest(
    agentId: 'primary:1',
    messages: [PromptUserMessage('hi')],
    reasoningMode: 'off',
    sampling: _sampling,
  );

  Future<EngineCompletionStart> complete() => runtime.complete(request);

  group('prompt measurement', () {
    test('only reads the limit, even for an oversized prompt', () async {
      await runtime.openPrimary('primary:1');
      clearInteractions(allocator);
      when(() => allocator.effectiveLimitFor(_lease)).thenReturn(4);
      final changes = <PoolSnapshot>[];
      final subscription = runtime.poolChanges.listen(changes.add);
      addTearDown(subscription.cancel);

      final count = await runtime.measure(request) as EnginePromptMeasured;
      expect(count.promptTokens, 8);
      expect(count.effectiveLimit, 4);
      await pumpEventQueue();
      expect(changes, isEmpty);
      verify(() => allocator.effectiveLimitFor(_lease)).called(1);
      verifyNoMoreInteractions(allocator);
      verifyZeroInteractions(scheduler);
    });

    test('anonymous measurement leaves all sequences available', () async {
      const anonymous = EngineCompletionRequest(
        messages: [PromptUserMessage('hi')],
        reasoningMode: 'off',
        sampling: _sampling,
      );
      final count = await runtime.measure(anonymous) as EnginePromptMeasured;
      expect(count.effectiveLimit, 128);
      verify(() => allocator.contextSize).called(1);
      verify(() => allocator.maxSequences).called(1);
      verifyNoMoreInteractions(allocator);
      verifyZeroInteractions(scheduler);
    });

    test('refuses unusable sessions before preparing the prompt', () async {
      Future<EngineCompletionRejection> reason() async =>
          (await runtime.measure(request) as EngineCompletionRejected).reason;

      expect(await reason(), EngineCompletionRejection.unknownAgent);
      await runtime.pause();
      expect(await reason(), EngineCompletionRejection.suspended);
      await runtime.dispose();
      expect(await reason(), EngineCompletionRejection.disposed);
      verifyZeroInteractions(tokenizer);
    });
  });

  test('applies local context once before measuring leased prompts', () async {
    runtime = ScheduledEngineCompletionRuntime(
      allocator: allocator,
      scheduler: scheduler,
      tokenizer: tokenizer,
      profile: ModelProfiles.qwen3,
      defaultSampling: _sampling,
      systemNote: (_) => 'local facts',
    );
    await runtime.openPrimary('primary:1');
    when(() => allocator.reservePrompt(_lease, 8)).thenReturn(false);
    await runtime.measure(request);
    await complete();
    await runtime.complete(
      const EngineCompletionRequest(
        agentId: 'primary:1',
        messages: [PromptSystemMessage('existing'), PromptUserMessage('hi')],
        reasoningMode: 'off',
        sampling: _sampling,
      ),
    );
    final requests = verify(
      () => tokenizer.tokenize(captureAny()),
    ).captured.cast<TokenizeRequest>();
    expect(requests, hasLength(3));
    expect(requests.first.text, requests[1].text);
    expect(requests.first.addSpecial, requests[1].addSpecial);
    expect(requests.first.text, contains('local facts'));
    expect(requests.last.text, contains('existing\n\nlocal facts'));
    expect('local facts'.allMatches(requests.last.text), hasLength(1));
  });

  test('a failed reservation leaves the session available', () async {
    await runtime.openPrimary('primary:1');
    when(() => allocator.reservePrompt(_lease, 8)).thenReturn(false);
    for (var attempt = 0; attempt < 2; attempt++) {
      final result = await complete() as EngineCompletionRejected;
      expect(result.reason, EngineCompletionRejection.noCapacity);
    }
    expect(runtime.pool.agents.single.id, 'primary:1');
    verifyNever(() => scheduler.stepBatch());
    when(
      () => scheduler.release(_lease),
    ).thenReturn(const ReleaseLeaseSucceeded());
    await runtime.dispose();
  });

  test(
    'resume preserves a failed queued release until the owner retries',
    () async {
      await runtime.openPrimary('primary:1');
      await runtime.pause();
      expect(await runtime.close('primary:1'), isA<AgentClosePending>());
      verifyNever(() => scheduler.release(_lease));
      when(() => scheduler.release(_lease)).thenReturn(
        const ReleaseLeaseFailed(
          reason: ReleaseLeaseFailureReason.schedulerFailure,
        ),
      );
      runtime.resume(tokenizer: tokenizer, preparer: null);
      expect(runtime.pool.agents.single.id, 'primary:1');
      expect(await runtime.close('primary:1'), isA<AgentCloseFailed>());
      verify(() => scheduler.release(_lease)).called(1);
      when(
        () => scheduler.release(_lease),
      ).thenReturn(const ReleaseLeaseSucceeded());
      expect(await runtime.close('primary:1'), isA<AgentLeaseClosed>());
      verify(() => scheduler.release(_lease)).called(1);
      expect(runtime.pool.agents, isEmpty);
      await runtime.dispose();
    },
  );

  test('a refused close keeps the lease charged and can be retried', () async {
    await runtime.openPrimary('primary:1');
    when(() => scheduler.release(_lease)).thenReturn(
      const ReleaseLeaseFailed(
        reason: ReleaseLeaseFailureReason.schedulerFailure,
      ),
    );
    expect(await runtime.close('primary:1'), isA<AgentCloseFailed>());
    expect(runtime.pool.agents.single.id, 'primary:1');
    when(
      () => scheduler.release(_lease),
    ).thenReturn(const ReleaseLeaseSucceeded());
    expect(await runtime.close('primary:1'), isA<AgentLeaseClosed>());
    expect(runtime.pool.agents, isEmpty);
    await runtime.dispose();
  });

  test('reports its context size and agent count', () async {
    expect(runtime.contextSize, 256);
    expect(runtime.maxAgents, 2);
  });

  test('a backend failure to lease answers failed', () async {
    when(
      () => allocator.reservePrimary(sampling: any(named: 'sampling')),
    ).thenReturn(
      const ReserveLeaseFailed(
        reason: ReserveLeaseFailureReason.schedulerFailure,
      ),
    );

    expect(
      await runtime.openPrimary('primary:1'),
      isA<AgentLeaseFailed>().having(
        (failed) => failed.message,
        'message',
        'schedulerFailure',
      ),
    );
  });

  test('an invalid claim answers insufficient claim', () async {
    when(
      () => allocator.reserveSubagent(
        contextSize: any(named: 'contextSize'),
        sampling: any(named: 'sampling'),
      ),
    ).thenReturn(
      const ReserveLeaseFailed(
        reason: ReserveLeaseFailureReason.invalidClaimSize,
      ),
    );

    expect(
      await runtime.openSubagent('sub:a'),
      isA<AgentLeaseInsufficientClaim>(),
    );
  });

  test('a prompt that cannot be tokenized is rejected', () async {
    when(
      () => tokenizer.tokenize(any()),
    ).thenReturn(const TokenizeFailed(message: 'no vocab', stackTrace: ''));
    await runtime.openPrimary('primary:1');

    final rejection = isA<EngineCompletionRejected>()
        .having(
          (rejected) => rejected.reason,
          'reason',
          EngineCompletionRejection.promptUnreadable,
        )
        .having((rejected) => rejected.message, 'message', 'no vocab');
    expect(await runtime.measure(request), rejection);
    expect(await complete(), rejection);
  });

  test('a step that drops the completion fails it', () async {
    when(
      () => scheduler.stepBatch(
        samples: any(named: 'samples'),
        materializes: any(named: 'materializes'),
      ),
    ).thenReturn(const SequenceStepResults(samples: {}, materializes: {}));
    await runtime.openPrimary('primary:1');

    final events = await (await complete() as EngineCompletionStarted).events
        .toList();

    expect(
      events.single,
      isA<EngineCompletionFailed>()
          .having(
            (failed) => failed.failure,
            'failure',
            EngineCompletionFailure.engineFailed,
          )
          .having((failed) => failed.message, 'message', 'missingBatchResult'),
    );
  });

  test('a step that drops a decoding completion fails it', () async {
    when(
      () => scheduler.stepBatch(
        samples: any(named: 'samples'),
        materializes: any(named: 'materializes'),
      ),
    ).thenAnswer((invocation) {
      final materializes =
          invocation.namedArguments[#materializes]
              as List<SequenceMaterializeRequest>;
      return SequenceStepResults(
        samples: const {},
        materializes: {
          for (final request in materializes)
            request.lease: SequenceMaterializeSucceeded(
              sequenceId: 1,
              positionMin: 0,
              positionMax: 7,
              materialization: SequenceMaterialization(
                tokens: request.tokens,
                materializedTokenCount: request.tokens.length,
                positionMax: 7,
                strategy: MaterializationStrategy.fullPrefill,
                reusedTokenCount: 0,
              ),
            ),
        },
      );
    });
    await runtime.openPrimary('primary:1');

    final events = await (await complete() as EngineCompletionStarted).events
        .toList();

    expect(
      (events.last as EngineCompletionFailed).failure,
      EngineCompletionFailure.engineFailed,
    );
  });

  test('a sampler the backend cannot rebuild rejects the completion', () async {
    when(() => scheduler.setSampling(any(), any())).thenReturn(
      const SequenceSetSamplingFailed(
        reason: SequenceSchedulerFailureReason.backendFailure,
      ),
    );
    await runtime.openPrimary('primary:1');

    final started = await runtime.complete(
      const EngineCompletionRequest(
        agentId: 'primary:1',
        messages: [PromptUserMessage('hi')],
        reasoningMode: 'off',
        sampling: EngineSampling(temperature: 0.1),
      ),
    );

    expect(
      started,
      isA<EngineCompletionRejected>().having(
        (rejected) => rejected.reason,
        'reason',
        EngineCompletionRejection.engineFailed,
      ),
    );
    when(
      () => scheduler.setSampling(any(), any()),
    ).thenReturn(const SequenceSetSamplingSucceeded());
    when(
      () => scheduler.stepBatch(
        samples: any(named: 'samples'),
        materializes: any(named: 'materializes'),
      ),
    ).thenReturn(const SequenceStepResults(samples: {}, materializes: {}));
    await (await runtime.complete(
              const EngineCompletionRequest(
                agentId: 'primary:1',
                messages: [PromptUserMessage('hi')],
                reasoningMode: 'off',
                sampling: EngineSampling(temperature: 0.1),
              ),
            )
            as EngineCompletionStarted)
        .events
        .drain<void>();
    verify(() => scheduler.setSampling(any(), any())).called(2);
  });

  test('a step that throws fails every live completion', () async {
    when(
      () => scheduler.stepBatch(
        samples: any(named: 'samples'),
        materializes: any(named: 'materializes'),
      ),
    ).thenThrow(StateError('the context fell over'));
    await runtime.openPrimary('primary:1');

    final events = await (await complete() as EngineCompletionStarted).events
        .toList();

    expect(
      events.single,
      isA<EngineCompletionFailed>()
          .having(
            (failed) => failed.failure,
            'failure',
            EngineCompletionFailure.engineFailed,
          )
          .having(
            (failed) => failed.message,
            'message',
            contains('the context fell over'),
          ),
    );
    expect(await complete(), isA<EngineCompletionStarted>());
  });
}
