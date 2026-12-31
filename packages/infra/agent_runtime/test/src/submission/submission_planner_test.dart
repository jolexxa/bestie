import 'dart:async';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../../helpers.dart';

final class _MockMeasurer extends Mock implements PromptMeasurer {}

const _request = CompletionRequest(
  model: 'test',
  messages: [
    CompletionSystemMessage('rules'),
    CompletionUserMessage('question'),
    CompletionToolResultMessage(toolCallId: '1', name: 'echo', content: 'hi'),
  ],
  compactionRatio: 0.75,
);

void main() {
  late _MockMeasurer measurer;
  late SubmissionPlanner planner;
  late CancellationTokenSource cancellation;

  setUpAll(() => registerFallbackValue(_request));

  setUp(() {
    measurer = _MockMeasurer();
    planner = SubmissionPlanner(measurer: measurer);
    cancellation = CancellationTokenSource();
  });

  Future<SubmissionPlan> measured(
    PromptMeasurement count, {
    CompletionRequest request = _request,
  }) async {
    when(
      () => measurer.measure(any(), cancellationToken: cancellation.token),
    ).thenAnswer((_) async => count);
    return await planner.plan(
          request,
          contextWindow: 1000,
          optionalEntries: [userEntry('first'), userEntry('second')],
          cancellationToken: cancellation.token,
        )
        as SubmissionPlan;
  }

  test('required content alone bypasses measurement', () async {
    final plan =
        await planner.plan(
              _request,
              contextWindow: 1000,
              cancellationToken: cancellation.token,
            )
            as SubmissionPlan;
    verifyZeroInteractions(measurer);
    expect(plan.request.messages, _request.messages);
    expect(plan.request, same(plan.requiredRequest));
    expect(plan.includedEntries, isEmpty);
  });

  test(
    'a pre-cancelled plan never starts measurement',
    () async {
      cancellation.cancel();
      final result = await planner.plan(
        _request,
        contextWindow: 1000,
        optionalEntries: [userEntry('extra')],
        cancellationToken: cancellation.token,
      );
      expect(result, isA<SubmissionPlanningCancelled>());
      verifyZeroInteractions(measurer);
    },
  );

  test(
    'the measured request and fallback survive changes to their sources',
    () async {
      final result = Completer<PromptMeasurement>();
      when(
        () => measurer.measure(any(), cancellationToken: cancellation.token),
      ).thenAnswer((_) => result.future);
      final messages = _request.messages.toList();
      final extra = userEntry('extra');
      final entries = [extra];
      final pending = planner.plan(
        CompletionRequest(model: 'test', messages: messages),
        contextWindow: 1000,
        optionalEntries: entries,
        cancellationToken: cancellation.token,
      );
      messages.clear();
      entries.clear();
      extra.blocks.clear();
      result.complete(const ExactTokenCount(999));

      final plan = await pending as SubmissionPlan;
      final measuredRequest = verify(
        () => measurer.measure(
          captureAny(),
          cancellationToken: cancellation.token,
        ),
      ).captured.single;
      expect(plan.request, same(measuredRequest));
      expect(plan.requiredRequest.messages, _request.messages);
      expect(plan.request.messages.take(3), _request.messages);
      expect(
        (plan.request.messages.last as CompletionUserMessage).text,
        'extra',
      );
      expect(plan.includedEntries.single.id, extra.id);
      expect(plan.includedEntries.single.blocks, hasLength(1));
      expect(plan.includedEntries.single.blocks.clear, throwsUnsupportedError);
      expect(plan.includedEntries.clear, throwsUnsupportedError);
    },
  );

  test(
    'defers the whole batch at the effective compaction threshold',
    () async {
      const count = ExactTokenCount(150, effectiveLimit: 201);
      final plan = await measured(count);
      expect(plan.budget.contextLimit, 201);
      expect(plan.budget.compactAt, 150);
      expect(plan.candidateMeasurement, same(count));
      expect(plan.includedEntries, isEmpty);
      expect(plan.request, same(plan.requiredRequest));
      expect(plan.request.messages, _request.messages);
    },
  );

  test('admits the complete ordered batch just below the threshold', () async {
    final plan = await measured(
      const ExactTokenCount(149, effectiveLimit: 201),
    );
    expect(plan.includedEntries, hasLength(2));
    expect(
      plan.request.messages.whereType<CompletionUserMessage>().map(
        (m) => m.text,
      ),
      ['question', 'first', 'second'],
    );
  });

  test('reserves the configured output within the full window', () async {
    const request = CompletionRequest(
      model: 'test',
      messages: [CompletionUserMessage('prompt')],
      sampling: CompletionSampling(maxOutputTokens: 300),
      compactionRatio: 0.75,
    );
    final fits = await measured(const ExactTokenCount(700), request: request);
    final full = await measured(const ExactTokenCount(701), request: request);
    expect(fits.budget.outputTokens, 300);
    expect(fits.includedEntries, hasLength(2));
    expect(full.includedEntries, isEmpty);
    expect(full.request.sampling.maxOutputTokens, 300);
    expect(full.request.messages, request.messages);
  });

  test('allows for uncertainty when only an estimate is available', () async {
    final fits = await measured(const EstimatedTokenCount(680));
    final tight = await measured(const EstimatedTokenCount(681));
    expect(fits.includedEntries, hasLength(2));
    expect(tight.includedEntries, isEmpty);
  });

  test('unavailable measurement still offers bounded context', () async {
    final plan = await measured(const MeasurementUnavailable());
    expect(plan.includedEntries, hasLength(2));
    expect(plan.requiredRequest.messages, _request.messages);
  });

  test('a backend without a measurer can include optional context', () async {
    const remote = SubmissionPlanner.unmeasured();
    final plan =
        await remote.plan(
              _request,
              contextWindow: 1000,
              optionalEntries: [userEntry('extra')],
              cancellationToken: cancellation.token,
            )
            as SubmissionPlan;
    expect(plan.candidateMeasurement, isA<MeasurementUnavailable>());
    expect(plan.includedEntries, hasLength(1));
    expect(plan.request.messages, hasLength(4));
  });

  test(
    'cancellation settles planning while measurement is outstanding',
    () async {
      final result = Completer<PromptMeasurement>();
      when(
        () => measurer.measure(any(), cancellationToken: cancellation.token),
      ).thenAnswer((_) => result.future);
      final pending = planner.plan(
        _request,
        contextWindow: 1000,
        optionalEntries: [userEntry('extra')],
        cancellationToken: cancellation.token,
      );
      cancellation.cancel();
      expect(await pending, isA<SubmissionPlanningCancelled>());
      result.complete(const ExactTokenCount(1));
      verify(
        () => measurer.measure(any(), cancellationToken: cancellation.token),
      ).called(1);
    },
  );
}
