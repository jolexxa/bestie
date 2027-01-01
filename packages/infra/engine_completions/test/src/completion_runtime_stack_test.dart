import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:engine_completions/engine_completions.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_scheduler/engine_scheduler.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../helpers/scripted_backend.dart';

const _sampling = EngineSampling(temperature: 0.7);
const _system = PromptSystemMessage('You are terse.');
const _toolCallReply =
    'Let me look.\n<tool_call>\n'
    '{"name": "read", "arguments": {"path": "a.txt"}}\n'
    '</tool_call>';

final class _Stack {
  _Stack({
    required Map<SequenceId, List<String>> replies,
    int contextSize = 2048,
    PromptPreparer? preparer,
    ModelProfile? profile,
  }) : backend = ScriptedSequences(replies: replies) {
    final context = ScriptedContext(
      contextSize: contextSize,
      sequences: backend,
    );
    allocator = LeaseAllocator(context: context);
    scheduler = BatchingSequenceScheduler(
      sequences: backend,
      allocator: allocator,
    );
    runtime = ScheduledEngineCompletionRuntime(
      allocator: allocator,
      scheduler: scheduler,
      tokenizer: const ByteTokenizer(),
      preparer: preparer,
      profile: profile ?? ModelProfiles.qwen3,
      defaultSampling: _sampling,
      callIdMinter: CallIdMinter(now: () => DateTime.utc(2026, 2)),
    );
  }

  final ScriptedSequences backend;
  late final LeaseAllocator allocator;
  late final BatchingSequenceScheduler scheduler;
  late final ScheduledEngineCompletionRuntime runtime;

  Stream<EngineCompletionEvent> start(
    List<PromptMessage> messages, {
    String? agentId,
    List<PromptTool> tools = const [],
    int? maxTokens,
    List<String> stopSequences = const [],
    EngineSampling sampling = _sampling,
    String reasoningMode = 'off',
  }) => Stream.fromFuture(
    runtime.complete(
      EngineCompletionRequest(
        agentId: agentId,
        messages: messages,
        tools: tools,
        reasoningMode: reasoningMode,
        sampling: sampling,
        maxTokens: maxTokens,
        stopSequences: stopSequences,
      ),
    ),
  ).asyncExpand((started) => (started as EngineCompletionStarted).events);

  String prompt(List<PromptMessage> messages) => ModelProfiles.qwen3.formatter
      .format(messages: messages, tools: const [], reasoningMode: 'off');
}

String _text(List<EngineCompletionEvent> events) => [
  for (final event in events)
    if (event case EngineCompletionTextDelta(:final text)) text,
].join();

EngineCompletionFinished _finished(List<EngineCompletionEvent> events) =>
    events.last as EngineCompletionFinished;

int _commonPrefix(String first, String second) {
  final firstBytes = utf8.encode(first);
  final secondBytes = utf8.encode(second);
  var length = 0;
  while (length < firstBytes.length &&
      length < secondBytes.length &&
      firstBytes[length] == secondBytes[length]) {
    length += 1;
  }
  return length;
}

class _Preparer extends Mock implements PromptPreparer {}

class _Inputs extends Mock implements BackgroundEmbeddings {}

void main() {
  test(
    'pause drains admitted work, retains claims and defers lease releases',
    () async {
      final stack = _Stack(
        replies: {
          1: ['alpha', 'beta'],
          2: ['helper'],
          3: ['peer'],
        },
      );
      final runtime = stack.runtime;
      addTearDown(runtime.dispose);
      await runtime.openPrimary('a');
      await runtime.openSubagent('b');
      final primary = stack.start([_system], agentId: 'a').toList();
      final helper = stack.start([_system], agentId: 'b').toList();
      final peer = stack.start([_system]).toList();
      final paused = runtime.pause();
      expect(await runtime.openSubagent('c'), isA<AgentLeaseFailed>());
      final refused =
          await runtime.complete(
                const EngineCompletionRequest(
                  messages: [_system],
                  reasoningMode: 'off',
                  sampling: _sampling,
                ),
              )
              as EngineCompletionRejected;
      expect(refused.reason, EngineCompletionRejection.suspended);
      await paused;
      expect(_text(await primary), 'alpha');
      expect(_text(await helper), 'helper');
      expect(_text(await peer), 'peer');
      final saved = runtime.pool;
      expect(saved.borrowedTokens, 0);
      expect(saved.agents, hasLength(2));
      expect(await runtime.close('b'), isA<AgentClosePending>());
      expect(runtime.pool.agents, hasLength(2));
      stack.allocator.rebind(
        ScriptedContext(
          contextSize: runtime.contextSize,
          sequences: stack.backend,
        ),
      );
      stack.scheduler.rebind(stack.backend);
      runtime.resume(tokenizer: const ByteTokenizer(), preparer: null);
      expect(
        runtime.pool.agents.single.usedTokens,
        saved.agents.first.usedTokens,
      );
      expect(
        _text(await stack.start([_system], agentId: 'a').toList()),
        'beta',
      );
      await runtime.pause();
      expect(await runtime.closeAll(), isA<AgentClosePending>());
      runtime.resume(tokenizer: const ByteTokenizer(), preparer: null);
      expect(runtime.pool.agents, isEmpty);
    },
  );
  group('image turns', () {
    final messages = [
      PromptUserMessage.parts([PromptImage(Uint8List(1))]),
    ];
    final request = EngineCompletionRequest(
      agentId: 'a',
      messages: messages,
      reasoningMode: 'off',
      sampling: _sampling,
    );
    late _Preparer preparer;
    late _Inputs inputs;
    late _Stack stack;
    setUp(() async {
      preparer = _Preparer();
      inputs = _Inputs();
      stack = _Stack(
        replies: {
          1: ['ok'],
        },
        contextSize: 128,
        preparer: preparer,
        profile: ModelProfiles.qwen4exp,
      );
      addTearDown(stack.runtime.dispose);
      await stack.runtime.openPrimary('a');
    });
    test('reports the submitted index after sorting replies by call', () async {
      final a = PromptImage(Uint8List(1));
      final b = PromptImage(Uint8List(2));
      when(
        () => preparer.prepare(any(), addBos: any(named: 'addBos')),
      ).thenAnswer((invocation) {
        final parts = invocation.positionalArguments.single as List<PromptPart>;
        expect(parts.whereType<PromptImage>(), [a, b]);
        return const PromptPreparationFailed(
          'bad',
          image: ImageRejection(0, ImageRejectionKind.invalid),
        );
      });
      final rejected =
          await stack.runtime.complete(
                EngineCompletionRequest(
                  agentId: 'a',
                  messages: [
                    const PromptAssistantMessage(
                      toolCalls: [
                        ToolCallDefault(id: 'a', name: 'view', arguments: {}),
                        ToolCallDefault(id: 'b', name: 'view', arguments: {}),
                      ],
                    ),
                    PromptToolMessage.parts(
                      toolCallId: 'b',
                      name: 'view',
                      parts: [b],
                    ),
                    PromptToolMessage.parts(
                      toolCallId: 'a',
                      name: 'view',
                      parts: [a],
                    ),
                  ],
                  reasoningMode: 'off',
                  sampling: _sampling,
                ),
              )
              as EngineCompletionRejected;
      expect(
        rejected.image,
        const ImageRejection(1, ImageRejectionKind.invalid),
      );
      expect(rejected.promptTokens, isNull);
    });
    void prepare(int rows, {Future<EncodingResult> Function()? encode}) {
      final span = EmbeddingSpan(
        start: 1,
        extent: PromptExtent(tokenCount: rows, positionCount: 3),
        fingerprint: 'red',
        encoderId: 'encoder',
      );
      var ready = encode == null;
      when(() => inputs.needsEncoding(span)).thenAnswer((_) => !ready);
      if (encode != null) {
        when(() => inputs.encode(span)).thenAnswer((_) async {
          final result = await encode();
          ready = true;
          return result;
        });
      }
      when(
        () => preparer.prepare(any(), addBos: any(named: 'addBos')),
      ).thenReturn(
        PromptPrepared(
          PreparedPrompt(Int64List.fromList([1, 2]), [
            span,
          ]),
          resources: inputs,
        ),
      );
    }

    test('counts image rows and releases inputs without encoding', () async {
      prepare(126, encode: () => fail('Measurement encoded an image'));
      final count =
          await stack.runtime.measure(request) as EnginePromptMeasured;
      expect(count.promptTokens, 128);
      expect(count.effectiveLimit, 128);
      expect(stack.backend.inputs, isEmpty);
      expect(stack.runtime.pool.agents.single.pendingTokens, 0);
      verify(inputs.dispose).called(1);
      verifyNoMoreInteractions(inputs);
    });

    test('preserves the image issue when preparation fails', () async {
      const issue = ImageRejection(0, ImageRejectionKind.invalid);
      when(
        () => preparer.prepare(any(), addBos: any(named: 'addBos')),
      ).thenReturn(
        const PromptPreparationFailed('invalid image', image: issue),
      );
      final failure =
          await stack.runtime.measure(request) as EngineCompletionRejected;
      expect(failure.reason, EngineCompletionRejection.promptUnreadable);
      expect(failure.image, issue);
      expect(stack.backend.inputs, isEmpty);
    });

    test('a text peer completes while the admitted image waits', () async {
      final peerStack = _Stack(
        replies: {
          1: ['image'],
          2: ['text'],
        },
        preparer: preparer,
        profile: ModelProfiles.qwen4exp,
      );
      addTearDown(peerStack.runtime.dispose);
      await peerStack.runtime.openPrimary('a');
      await peerStack.runtime.openSubagent('peer');
      final started = Completer<void>();
      final ready = Completer<EncodingResult>();
      prepare(
        100,
        encode: () {
          started.complete();
          return ready.future;
        },
      );
      final response = peerStack.start(messages, agentId: 'a').toList();
      await started.future;
      final peer = await peerStack.start([
        const PromptUserMessage('hi'),
      ], agentId: 'peer').toList();
      expect(_text(peer), 'text');
      expect(peerStack.backend.inputs, isNot(contains(inputs)));
      ready.complete(const EncodingSucceeded());
      final events = await response;
      expect(
        events
            .whereType<EngineCompletionPrefillProgressed>()
            .map((e) => e.imageStage)
            .nonNulls,
        [ImageStage.queued, ImageStage.encoding],
      );
      expect(_finished(events).usage.promptTokens, 102);
      verify(inputs.dispose).called(1);
    });
    test(
      'reserves all rows while parked and drains a cancelled encode',
      () async {
        final started = Completer<void>();
        final ready = Completer<EncodingResult>();
        prepare(
          100,
          encode: () {
            started.complete();
            return ready.future;
          },
        );
        final result =
            await stack.runtime.complete(request) as EngineCompletionStarted;
        final sub = result.events.listen((_) {});
        await started.future;
        final lease = stack.runtime.pool.agents.single;
        expect(lease.usedTokens + lease.pendingTokens, 103);
        expect(
          await stack.runtime.openSubagent('b'),
          isA<AgentLeaseInsufficientClaim>(),
        );
        await sub.cancel();
        await pumpEventQueue();
        expect(stack.runtime.pool.agents.single.pendingTokens, 0);
        expect(await stack.runtime.openSubagent('b'), isA<AgentLeaseOpened>());
        final closing = stack.runtime.dispose();
        await pumpEventQueue();
        verifyNever(inputs.dispose);
        ready.complete(const EncodingSucceeded());
        await closing;
        verify(inputs.dispose).called(1);
        expect(stack.backend.inputs, isNot(contains(inputs)));
      },
    );
    test(
      'an encoder exception terminates one request and frees its inputs',
      () async {
        prepare(50, encode: () => throw StateError('encoder offline'));
        final result = await stack.start(messages, agentId: 'a').toList();
        expect(result.last, isA<EngineCompletionFailed>());
        verify(inputs.dispose).called(1);
      },
    );
    test(
      'one preparation supplies admission, prefill and reported usage',
      () async {
        prepare(100);
        final events = await stack.start(messages, agentId: 'a').toList();
        expect(_finished(events).usage.promptTokens, 102);
        expect(stack.backend.inputs, [null, inputs, null]);
        verify(
          () => preparer.prepare(any(), addBos: any(named: 'addBos')),
        ).called(1);
        verify(inputs.dispose).called(1);
      },
    );
    test(
      'one extra row rejects before prefill and releases the input',
      () async {
        prepare(126);
        final result =
            await stack.runtime.complete(request) as EngineCompletionRejected;
        expect(result.promptTokens, 128);
        expect(stack.backend.inputs, isEmpty);
        verify(inputs.dispose).called(1);
      },
    );
    test('closing the lease cancels an admitted input', () async {
      prepare(100);
      final turn =
          await stack.runtime.complete(request) as EngineCompletionStarted;
      await stack.runtime.close('a');
      await turn.events.drain<void>();
      verify(inputs.dispose).called(1);
    });
    test('requires both an image formatter and a projector', () async {
      for (final other in [
        _Stack(replies: {}, preparer: preparer),
        _Stack(replies: {}, profile: ModelProfiles.qwen4exp),
      ]) {
        addTearDown(other.runtime.dispose);
        await other.runtime.openPrimary('a');
        final rejected =
            await other.runtime.complete(request) as EngineCompletionRejected;
        expect(rejected.reason, EngineCompletionRejection.promptUnreadable);
      }
    });
  });

  group('ScheduledEngineCompletionRuntime over the batching scheduler', () {
    test('measurement observes changes in the space leased to peers', () async {
      final stack = _Stack(replies: {});
      final runtime = stack.runtime;
      addTearDown(runtime.dispose);
      Future<int> limit(String id) async {
        final result = await runtime.measure(
          EngineCompletionRequest(
            agentId: id,
            messages: [_system],
            reasoningMode: 'off',
            sampling: _sampling,
          ),
        );
        return (result as EnginePromptMeasured).effectiveLimit;
      }

      await runtime.openPrimary('primary');
      expect(await limit('primary'), 2048);
      await runtime.openSubagent('peer');
      expect(await limit('peer'), 512);
      expect(await limit('primary'), 1536);
      await runtime.close('peer');
      expect(await limit('primary'), 2048);
    });

    test(
      'template, tools and reasoning count exactly as in generation',
      () async {
        const request = EngineCompletionRequest(
          agentId: 'primary',
          messages: [_system, PromptUserMessage('Inspect the workspace')],
          tools: [
            PromptTool(name: 'list', description: 'List files', parameters: {}),
          ],
          reasoningMode: 'on',
          sampling: _sampling,
        );
        for (final profile in [ModelProfiles.qwen3, ModelProfiles.qwen35]) {
          final stack = _Stack(
            replies: {
              1: ['ok'],
            },
            profile: profile,
          );
          final runtime = stack.runtime;
          addTearDown(runtime.dispose);
          await runtime.openPrimary('primary');
          final measured =
              await runtime.measure(request) as EnginePromptMeasured;
          final started =
              await runtime.complete(request) as EngineCompletionStarted;
          final usage = _finished(await started.events.toList()).usage;
          expect(measured.promptTokens, usage.promptTokens);
        }
      },
    );

    test(
      'exact soft threshold rejects before changing the existing cache',
      () async {
        final stack = _Stack(
          replies: {
            1: ['ok'],
          },
          contextSize: 256,
        );
        await stack.runtime.openPrimary('primary:1');
        await stack.start([
          const PromptUserMessage('hi'),
        ], agentId: 'primary:1').drain<void>();
        final before = stack.backend.log.length;
        const messages = [PromptUserMessage('inspect')];
        final tokens = stack.prompt(messages).length;
        final request = EngineCompletionRequest(
          agentId: 'primary:1',
          messages: messages,
          reasoningMode: 'off',
          sampling: const EngineSampling(seed: 3),
          compactionRatio: tokens / 256,
        );
        final measured =
            await stack.runtime.measure(request) as EnginePromptMeasured;
        expect(measured.promptTokens, tokens);
        expect(measured.effectiveLimit, 256);
        final rejected =
            await stack.runtime.complete(request) as EngineCompletionRejected;
        expect(rejected.promptTokens, tokens);
        expect(rejected.effectiveLimit, 256);
        expect(stack.backend.log, hasLength(before));
        expect(stack.runtime.pool.agents.single.pendingTokens, 0);
        await stack.runtime.dispose();
      },
    );

    test(
      'a cancelled turn cannot settle its replacement after a refused close',
      () async {
        final stack = _Stack(replies: {}, contextSize: 256);
        addTearDown(stack.runtime.dispose);
        await stack.runtime.openPrimary('primary:1');
        final request = EngineCompletionRequest(
          agentId: 'primary:1',
          messages: [PromptUserMessage('x' * 130)],
          reasoningMode: 'off',
          sampling: _sampling,
        );
        final first =
            await stack.runtime.complete(request) as EngineCompletionStarted;
        stack.backend.releaseFailure = const ReleaseSequenceFailed(
          message: 'busy',
          stackTrace: '',
        );
        expect(await stack.runtime.close('primary:1'), isA<AgentCloseFailed>());
        expect(
          await stack.runtime.complete(request),
          isA<EngineCompletionRejected>(),
        );
        expect(
          await stack.runtime.openPrimary('primary:1'),
          isA<AgentLeaseFailed>(),
        );
        stack.backend.releaseFailure = null;
        expect(await stack.runtime.close('primary:1'), isA<AgentLeaseClosed>());
        await stack.runtime.openPrimary('primary:2');
        expect(
          await stack.runtime.close('primary:1'),
          isA<AgentLeaseUnknown>(),
        );
        final next =
            await stack.runtime.complete(
                  EngineCompletionRequest(
                    agentId: 'primary:2',
                    messages: request.messages,
                    reasoningMode: 'off',
                    sampling: _sampling,
                  ),
                )
                as EngineCompletionStarted;
        expect(await first.events.last, isA<EngineCompletionFailed>());
        final events = StreamIterator(next.events);
        addTearDown(events.cancel);
        expect(await events.moveNext(), isTrue);
        expect(events.current, isA<EngineCompletionPrefillProgressed>());
        expect(
          stack.runtime.pool.agents.single.pendingTokens,
          greaterThan(192),
        );
        expect(
          await stack.runtime.openSubagent('sub:1'),
          isA<AgentLeaseInsufficientClaim>(),
        );
      },
    );

    test('new claims cannot interrupt a prefill between slices', () async {
      final stack = _Stack(replies: {}, contextSize: 256);
      await stack.runtime.openPrimary('primary:1');
      final started =
          await stack.runtime.complete(
                EngineCompletionRequest(
                  agentId: 'primary:1',
                  messages: [PromptUserMessage('x' * 130)],
                  reasoningMode: 'off',
                  sampling: _sampling,
                ),
              )
              as EngineCompletionStarted;
      expect(stack.runtime.pool.agents.single.pendingTokens, greaterThan(192));
      expect(
        await stack.runtime.openSubagent('sub:1'),
        isA<AgentLeaseInsufficientClaim>(),
      );
      await started.events.listen(null).cancel();
      await Future<void>.delayed(Duration.zero);
      expect(stack.runtime.pool.agents.single.pendingTokens, 0);
      expect(
        await stack.runtime.openSubagent('sub:1'),
        isA<AgentLeaseOpened>(),
      );
      await stack.runtime.dispose();
    });

    test('measuring another prompt preserves the cached prefix', () async {
      final stack = _Stack(
        replies: {
          1: ['Hello there.', 'Fine.'],
        },
      );
      expect(
        await stack.runtime.openPrimary('primary:1'),
        isA<AgentLeaseOpened>().having(
          (opened) => opened.claimedTokens,
          'claimedTokens',
          0,
        ),
      );

      final firstTurn = [_system, const PromptUserMessage('hi')];
      final first = await stack.start(firstTurn, agentId: 'primary:1').toList();
      expect(_text(first), 'Hello there.');
      final firstPrompt = stack.prompt(firstTurn);
      expect(
        _finished(first).usage,
        isA<EngineCompletionUsage>()
            .having((usage) => usage.promptTokens, 'prompt', firstPrompt.length)
            .having((usage) => usage.completionTokens, 'completion', 12)
            .having((usage) => usage.cachedTokens, 'cached', 0),
      );
      expect(_finished(first).reason, EngineCompletionStopReason.stop);
      final stepsAfterFirst = stack.backend.steps.length;

      await stack.runtime.measure(
        const EngineCompletionRequest(
          agentId: 'primary:1',
          messages: [PromptUserMessage('An unrelated prompt')],
          reasoningMode: 'on',
          sampling: EngineSampling(seed: 7),
        ),
      );

      final secondTurn = [
        ...firstTurn,
        const PromptAssistantMessage(content: 'Hello there.'),
        const PromptUserMessage('how are you?'),
      ];
      final second = await stack
          .start(secondTurn, agentId: 'primary:1')
          .toList();
      final secondPrompt = stack.prompt(secondTurn);
      final reused = _commonPrefix(
        '$firstPrompt${'Hello there.'}',
        secondPrompt,
      );

      expect(_text(second), 'Fine.');
      expect(_finished(second).usage.cachedTokens, reused);
      expect(reused, greaterThan(firstPrompt.length ~/ 2));
      expect(
        stack.backend.prefilledInto(1, afterStep: stepsAfterFirst),
        secondPrompt.length - reused,
      );
      expect(stack.backend.log.whereType<ClearOperation>(), isEmpty);
    });

    test('parallel subagents decode in the same steps', () async {
      final stack = _Stack(
        replies: {
          1: ['one one one'],
          2: ['two two two'],
        },
      );
      await stack.runtime.openSubagent('sub:a');
      await stack.runtime.openSubagent('sub:b');

      final results = await Future.wait([
        stack.start([const PromptUserMessage('a')], agentId: 'sub:a').toList(),
        stack.start([const PromptUserMessage('b')], agentId: 'sub:b').toList(),
      ]);

      expect(_text(results[0]), 'one one one');
      expect(_text(results[1]), 'two two two');
      final shared = stack.backend.steps.where(
        (step) => step.sampledSequences.toSet().containsAll([1, 2]),
      );
      expect(shared.length, greaterThanOrEqualTo(10));
      expect(
        stack.backend.steps.where((step) => step.sequences.length > 1),
        isNotEmpty,
      );
    });

    test('subagents claim an equal share of the context', () async {
      final stack = _Stack(replies: {});

      expect(
        await stack.runtime.openSubagent('sub:a'),
        isA<AgentLeaseOpened>().having(
          (opened) => opened.claimedTokens,
          'claimedTokens',
          512,
        ),
      );
    });

    test('opening an agent twice answers with its existing lease', () async {
      final stack = _Stack(replies: {});
      await stack.runtime.openPrimary('primary:1');

      expect(
        await stack.runtime.openPrimary('primary:1'),
        isA<AgentLeaseOpened>(),
      );
      expect(stack.backend.log.whereType<AcquireOperation>(), hasLength(1));
    });

    test('a second primary is refused for capacity', () async {
      final stack = _Stack(replies: {});
      await stack.runtime.openPrimary('primary:1');

      expect(
        await stack.runtime.openPrimary('primary:2'),
        isA<AgentLeaseNoCapacity>(),
      );
    });

    test('agents past the sequence count are refused for capacity', () async {
      final stack = _Stack(replies: {});
      for (final id in ['primary:1', 'sub:a', 'sub:b', 'sub:c']) {
        expect(
          await (id.startsWith('sub')
              ? stack.runtime.openSubagent(id)
              : stack.runtime.openPrimary(id)),
          isA<AgentLeaseOpened>(),
        );
      }

      expect(
        await stack.runtime.openSubagent('sub:d'),
        isA<AgentLeaseNoCapacity>(),
      );
    });

    test(
      'a subagent cannot claim context the primary already holds',
      () async {
        final stack = _Stack(
          replies: {
            1: ['ok'],
          },
        );
        await stack.runtime.openPrimary('primary:1');
        await stack.start([
          PromptUserMessage('x' * 1700),
        ], agentId: 'primary:1').toList();

        expect(
          await stack.runtime.openSubagent('sub:a'),
          isA<AgentLeaseInsufficientClaim>(),
        );
      },
    );

    test('a prompt larger than the agent can hold is rejected', () async {
      final stack = _Stack(replies: {});
      await stack.runtime.openSubagent('sub:a');

      final started = await stack.runtime.complete(
        EngineCompletionRequest(
          agentId: 'sub:a',
          messages: [PromptUserMessage('x' * 600)],
          reasoningMode: 'off',
          sampling: _sampling,
        ),
      );

      expect(
        started,
        isA<EngineCompletionRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          EngineCompletionRejection.promptTooLarge,
        ),
      );
    });

    test('cancelling the stream stops decoding and frees the agent', () async {
      final stack = _Stack(
        replies: {
          1: ['x' * 500, 'done'],
        },
      );
      await stack.runtime.openPrimary('primary:1');

      final firstDelta = Completer<void>();
      final subscription = stack
          .start([const PromptUserMessage('go')], agentId: 'primary:1')
          .listen((event) {
            if (event is EngineCompletionTextDelta && !firstDelta.isCompleted) {
              firstDelta.complete();
            }
          });
      await firstDelta.future;
      await subscription.cancel();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final stepsAtCancel = stack.backend.steps.length;
      await Future<void>.delayed(const Duration(milliseconds: 5));

      expect(stack.backend.steps.length, stepsAtCancel);
      expect(stack.backend.residentTokens(1), lessThan(500));

      final next = await stack.start([
        const PromptUserMessage('again'),
      ], agentId: 'primary:1').toList();
      expect(_text(next), 'done');
    });

    test('closing an agent cancels its running completion', () async {
      final stack = _Stack(
        replies: {
          1: ['x' * 500],
        },
      );
      await stack.runtime.openPrimary('primary:1');
      final events = stack.start([
        const PromptUserMessage('go'),
      ], agentId: 'primary:1');
      final collected = events.toList();
      await Future<void>.delayed(Duration.zero);

      expect(await stack.runtime.close('primary:1'), isA<AgentLeaseClosed>());

      expect(
        (await collected).last,
        isA<EngineCompletionFailed>().having(
          (failed) => failed.failure,
          'failure',
          EngineCompletionFailure.cancelled,
        ),
      );
      expect(stack.backend.log.last, isA<ReleaseOperation>());
    });

    test('a request naming no agent borrows a sequence for itself', () async {
      final stack = _Stack(
        replies: {
          1: ['borrowed'],
        },
      );
      final snapshots = <PoolSnapshot>[];
      stack.runtime.poolChanges.listen(snapshots.add);

      final events = await stack.start([
        const PromptUserMessage('hi'),
      ]).toList();

      expect(_text(events), 'borrowed');
      expect(stack.backend.log.first, isA<AcquireOperation>());
      expect(stack.backend.log.last, isA<ReleaseOperation>());
      expect(stack.runtime.pool.agents, isEmpty);
      expect(snapshots.every((snapshot) => snapshot.agents.isEmpty), isTrue);
    });

    test('length truncation invalidates even a complete call prefix', () async {
      final stack = _Stack(
        replies: {
          1: [_toolCallReply],
        },
      );
      addTearDown(stack.runtime.dispose);
      await stack.runtime.openPrimary('primary:1');
      final events = await stack
          .start(
            [const PromptUserMessage('read')],
            agentId: 'primary:1',
            maxTokens: _toolCallReply.length,
            tools: [
              const PromptTool(
                name: 'read',
                description: 'Read',
                parameters: {'type': 'object'},
              ),
            ],
          )
          .toList();
      expect(events.whereType<EngineCompletionToolCalled>(), isEmpty);
      expect(
        (events.last as EngineCompletionFailed).failure,
        EngineCompletionFailure.invalidToolCall,
      );
    });

    test(
      'rejects the entire local group after a malformed or truncated sibling',
      () async {
        const tool = PromptTool(
          name: 'read',
          description: 'Reads a file.',
          parameters: {'type': 'object'},
        );
        for (final tail in [
          '<tool_call>{"name":"read","arguments":[]}</tool_call>',
          '<tool_call>{"name":"read","arguments":{}}',
          '<tool_call>{broken</tool_call>',
          '<tool_call>',
        ]) {
          final stack = _Stack(
            replies: {
              1: ['$_toolCallReply$tail'],
            },
          );
          addTearDown(stack.runtime.dispose);
          await stack.runtime.openPrimary('primary:1');
          final events = await stack
              .start(
                [const PromptUserMessage('read')],
                agentId: 'primary:1',
                tools: [tool],
              )
              .toList();
          expect(events.whereType<EngineCompletionToolCalled>(), isEmpty);
          expect(
            (events.last as EngineCompletionFailed).failure,
            EngineCompletionFailure.invalidToolCall,
          );
        }
      },
    );

    test(
      'Harmony preserves the tool terminator consumed by the stop matcher',
      () async {
        const tool = PromptTool(
          name: 'read',
          description: 'Reads a file.',
          parameters: {'type': 'object', 'properties': <String, Object?>{}},
        );
        const reply =
            '<|channel|>commentary to=functions.read '
            '<|constrain|>json<|message|>{}<|call|>';
        final stack = _Stack(
          contextSize: 8192,
          profile: ModelProfiles.gptOss,
          replies: {
            1: [reply],
          },
        );
        addTearDown(stack.runtime.dispose);
        await stack.runtime.openPrimary('primary:1');
        final events = await stack
            .start(
              [const PromptUserMessage('read')],
              agentId: 'primary:1',
              tools: [tool],
              reasoningMode: 'low',
            )
            .toList();
        expect(
          events.whereType<EngineCompletionToolCalled>().single.arguments,
          isEmpty,
        );
        expect(_finished(events).reason, EngineCompletionStopReason.toolCalls);
      },
    );

    test('a tool call ends the completion with a tool-calls stop', () async {
      const tool = PromptTool(
        name: 'read',
        description: 'Reads a file.',
        parameters: {'type': 'object'},
      );
      final stack = _Stack(
        replies: {
          1: [_toolCallReply],
        },
      );
      await stack.runtime.openPrimary('primary:1');

      final events = await stack
          .start(
            [const PromptUserMessage('read a.txt')],
            agentId: 'primary:1',
            tools: [tool],
          )
          .toList();

      expect(
        events.whereType<EngineCompletionToolCalled>().single,
        isA<EngineCompletionToolCalled>()
            .having((call) => call.name, 'name', 'read')
            .having((call) => call.id, 'id', startsWith('call_'))
            .having(
              (call) => call.arguments,
              'arguments',
              {'path': 'a.txt'},
            ),
      );
      expect(_finished(events).reason, EngineCompletionStopReason.toolCalls);
    });

    test('max tokens ends the completion with a length stop', () async {
      final stack = _Stack(
        replies: {
          1: ['a long answer'],
        },
      );
      await stack.runtime.openPrimary('primary:1');

      final events = await stack
          .start(
            [const PromptUserMessage('hi')],
            agentId: 'primary:1',
            maxTokens: 3,
          )
          .toList();

      expect(_text(events), 'a l');
      expect(_finished(events).reason, EngineCompletionStopReason.length);
    });

    test('new sampling rebuilds the sequence before the next turn', () async {
      final stack = _Stack(
        replies: {
          1: ['one', 'two'],
        },
      );
      await stack.runtime.openPrimary('primary:1');
      await stack.start([
        const PromptUserMessage('a'),
      ], agentId: 'primary:1').toList();

      final events = await stack
          .start(
            [const PromptUserMessage('a')],
            agentId: 'primary:1',
            sampling: const EngineSampling(temperature: 0.1),
          )
          .toList();

      expect(_text(events), 'two');
      expect(stack.backend.log.whereType<SetSamplingOperation>(), hasLength(1));
      expect(stack.backend.log.whereType<ClearOperation>(), isEmpty);
      expect(
        _finished(events).usage.cachedTokens,
        stack.prompt([const PromptUserMessage('a')]).length - 1,
      );
    });

    test('a stop sequence ends the completion before it', () async {
      final stack = _Stack(
        replies: {
          1: ['keep this. STOP and not this'],
        },
      );
      await stack.runtime.openPrimary('primary:1');

      final events = await stack
          .start(
            [const PromptUserMessage('hi')],
            agentId: 'primary:1',
            stopSequences: const ['STOP'],
          )
          .toList();

      expect(_text(events), 'keep this. ');
      expect(_finished(events).reason, EngineCompletionStopReason.stop);
    });

    test('a borrowed sequence counts its claim until it settles', () async {
      final stack = _Stack(
        replies: {
          1: ['lent'],
        },
      );
      final snapshots = <PoolSnapshot>[];
      stack.runtime.poolChanges.listen(snapshots.add);

      final events = stack.start([const PromptUserMessage('hi')]);

      expect(stack.runtime.pool.borrowedTokens, 512);
      await events.toList();
      expect(stack.runtime.pool.borrowedTokens, 0);
      expect(
        [for (final snapshot in snapshots) snapshot.borrowedTokens],
        [512, 0],
      );
    });

    test(
      'the pool lists every leased agent and its resident tokens as they grow',
      () async {
        final stack = _Stack(
          replies: {
            1: ['hey'],
          },
        );
        final snapshots = <PoolSnapshot>[];
        stack.runtime.poolChanges.listen(snapshots.add);
        await stack.runtime.openPrimary('primary:1');
        await stack.runtime.openSubagent('sub:a');
        await stack.start([
          const PromptUserMessage('hi'),
        ], agentId: 'primary:1').toList();
        await Future<void>.delayed(Duration.zero);

        final pool = stack.runtime.pool;
        expect(pool.contextSize, 2048);
        expect(pool.maxAgents, 4);
        expect(
          [
            for (final agent in pool.agents)
              '${agent.id}=${agent.claimedTokens}',
          ],
          ['primary:1=0', 'sub:a=512'],
        );
        expect(snapshots[2].agents.first.pendingTokens, 72);
        expect(snapshots[3].agents.first.pendingTokens, 8);
        expect(pool.agents.first.pendingTokens, 0);
        expect(pool.agents.first, isA<PrimaryPoolLease>());
        expect(pool.agents.last, isA<SubagentPoolLease>());
        expect(pool.agents.first.usedTokens, stack.backend.residentTokens(1));
        expect(pool.agents.first.usedTokens, greaterThan(0));
        expect(
          [
            for (final snapshot in snapshots)
              [for (final agent in snapshot.agents) agent.usedTokens],
          ],
          [
            [0],
            [0, 0],
            [0, 0],
            [64, 0],
            [71, 0],
            [72, 0],
            [73, 0],
            [74, 0],
            [74, 0],
          ],
          reason: 'every step that changes what a sequence holds is published',
        );
      },
    );

    test('a request naming an agent without a lease is rejected', () async {
      final stack = _Stack(replies: {});

      expect(
        await stack.runtime.complete(
          const EngineCompletionRequest(
            agentId: 'ghost',
            messages: [PromptUserMessage('hi')],
            reasoningMode: 'off',
            sampling: _sampling,
          ),
        ),
        isA<EngineCompletionRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          EngineCompletionRejection.unknownAgent,
        ),
      );
    });

    test('an agent runs one completion at a time', () async {
      final stack = _Stack(
        replies: {
          1: ['first'],
        },
      );
      await stack.runtime.openPrimary('primary:1');
      final running = stack.start([
        const PromptUserMessage('hi'),
      ], agentId: 'primary:1').toList();

      expect(
        await stack.runtime.complete(
          const EngineCompletionRequest(
            agentId: 'primary:1',
            messages: [PromptUserMessage('again')],
            reasoningMode: 'off',
            sampling: _sampling,
          ),
        ),
        isA<EngineCompletionRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          EngineCompletionRejection.agentBusy,
        ),
      );
      expect(_text(await running), 'first');
    });

    test('a cancelled stream frees the agent before the next pump', () async {
      final stack = _Stack(
        replies: {
          1: ['first', 'second'],
        },
      );
      await stack.runtime.openPrimary('primary:1');
      const request = EngineCompletionRequest(
        agentId: 'primary:1',
        messages: [PromptUserMessage('hi')],
        reasoningMode: 'off',
        sampling: _sampling,
      );
      final first =
          await stack.runtime.complete(request) as EngineCompletionStarted;
      await first.events.listen(null).cancel();
      final second = await stack.runtime.complete(request);
      expect(second, isA<EngineCompletionStarted>());
      await (second as EngineCompletionStarted).events.drain<void>();
      await stack.runtime.dispose();
    });

    test(
      'a request naming no agent is refused when no sequence is free',
      () async {
        final stack = _Stack(replies: {});
        for (final id in ['sub:a', 'sub:b', 'sub:c', 'sub:d']) {
          await stack.runtime.openSubagent(id);
        }

        expect(
          await stack.runtime.complete(
            const EngineCompletionRequest(
              messages: [PromptUserMessage('hi')],
              reasoningMode: 'off',
              sampling: _sampling,
            ),
          ),
          isA<EngineCompletionRejected>().having(
            (rejected) => rejected.reason,
            'reason',
            EngineCompletionRejection.noCapacity,
          ),
        );
      },
    );

    test('closing an agent without a lease answers unknown', () async {
      final stack = _Stack(replies: {});

      expect(await stack.runtime.close('ghost'), isA<AgentLeaseUnknown>());
    });

    test('reasoning streams apart from the answer', () async {
      final stack = _Stack(
        replies: {
          1: ['<think>\nhmm\n</think>\n\nanswer'],
        },
      );
      await stack.runtime.openPrimary('primary:1');

      final events = await stack
          .start(
            [const PromptUserMessage('hi')],
            agentId: 'primary:1',
            reasoningMode: 'on',
          )
          .toList();

      expect(
        [
          for (final event in events)
            if (event case EngineCompletionReasoningDelta(:final text)) text,
        ].join().trim(),
        'hmm',
      );
      expect(_text(events).trim(), 'answer');
    });

    test('dispose cancels borrowed completions and refuses new ones', () async {
      final stack = _Stack(
        replies: {
          1: ['x' * 500],
        },
      );
      final collected = stack.start([const PromptUserMessage('go')]).toList();
      await Future<void>.delayed(Duration.zero);

      await stack.runtime.dispose();
      await stack.runtime.dispose();

      expect(
        (await collected).last,
        isA<EngineCompletionFailed>().having(
          (failed) => failed.failure,
          'failure',
          EngineCompletionFailure.cancelled,
        ),
      );
      expect(
        await stack.runtime.complete(
          const EngineCompletionRequest(
            messages: [PromptUserMessage('hi')],
            reasoningMode: 'off',
            sampling: _sampling,
          ),
        ),
        isA<EngineCompletionRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          EngineCompletionRejection.disposed,
        ),
      );
    });

    test('dispose releases subagents before the primary', () async {
      final stack = _Stack(replies: {});
      await stack.runtime.openPrimary('primary:1');
      await stack.runtime.openSubagent('sub:a');

      await stack.runtime.dispose();

      expect(
        [
          for (final operation
              in stack.backend.log.whereType<ReleaseOperation>())
            operation.sequenceId,
        ],
        [2, 1],
      );
      expect(
        await stack.runtime.openPrimary('primary:1'),
        isA<AgentLeaseFailed>(),
      );
    });
  });
}
