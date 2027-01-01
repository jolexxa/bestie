import 'dart:async';
import 'dart:typed_data';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../helpers.dart';

final class _MockCompletionClient extends Mock implements CompletionClient {}

final class _Requirements extends Mock implements SubmissionRequirements {}

final class _MockContext extends Mock implements SubmissionContext {}

ToolReply _reply(String callId) => ToolReply(
  entryId: TranscriptEntryId.v7(),
  blockId: TranscriptBlockId.v7(),
  response: ToolCallSucceeded(
    callId: callId,
    toolName: 'echo',
    content: 'ok',
  ),
);

_MockContext _context([List<TranscriptEntry> entries = const []]) {
  registerFallbackValue(const <TranscriptEntry>[]);
  final context = _MockContext();
  final required = _Requirements();
  when(() => required.current).thenReturn(true);
  when(() => required.messages).thenReturn(const []);
  when(() => context.requirements(any())).thenReturn(required);
  registerFallbackValue(TranscriptEntryId.v7());
  registerFallbackValue(const <TranscriptEntryId>[]);
  when(() => context.pending(any())).thenReturn(const []);
  when(() => context.launch(any())).thenReturn(true);
  when(() => context.accept(any())).thenAnswer((_) async => true);
  when(
    () => context.admit(any()),
  ).thenAnswer((_) async => StepAdmitted(entries));
  return context;
}

final class _MockPlanner extends Mock implements SubmissionPlanner {}

final class _MockMeasurer extends Mock implements PromptMeasurer {}

final class _MockAgentSessions extends Mock implements AgentSessions {}

const _primaryIdentity = AgentIdentity(
  id: 'primary:1',
  kind: AgentIdentityKind.primary,
);

const _helperIdentity = AgentIdentity(
  id: 'subagent:2',
  kind: AgentIdentityKind.subagent,
);

const _usage = CompletionUsageReported(promptTokens: 40, completionTokens: 20);

const _finished = CompletionFinished(CompletionStopReason.stop);

const _toolCall = CompletionToolCall(
  id: 'call_a',
  name: 'echo',
  rawArguments: '{"text":"hi"}',
);

List<CompletionEvent> _textReply(String text) => [
  CompletionTextDelta(text),
  _usage,
  _finished,
];

const List<CompletionEvent> _toolReply = [
  CompletionToolCallEmitted(_toolCall),
  _usage,
  CompletionFinished(CompletionStopReason.toolCalls),
];

/// An endpoint that opens every session and reports each one, claiming
/// [_claimFor] tokens, whenever the set of open sessions changes.
final class _Harness {
  _Harness({
    SubmissionPlanner planner = const SubmissionPlanner.unmeasured(),
    int maxAgents = 4,
    bool vision = false,
    int contextWindow = 1000,
    this.reservesSubagentClaims = false,
  }) : _contextWindow = contextWindow {
    registerFallbackValue(const CompletionRequest(model: '', messages: []));
    registerFallbackValue(_primaryIdentity);
    registerFallbackValue(CancellationToken.none);
    when(sessions.dispose).thenAnswer((_) async => const AgentLeaseClosed());
    when(() => sessions.pool).thenAnswer((_) => reports.stream);
    when(() => sessions.open(any())).thenAnswer((invocation) async {
      final agent = invocation.positionalArguments.single as AgentIdentity;
      openSessions.add(agent);
      reportOpenSessions();
      return AgentSessionOpened(claimedTokens: _claimFor(agent));
    });
    when(() => sessions.close(any())).thenAnswer((invocation) async {
      openSessions.remove(invocation.positionalArguments.single);
      reportOpenSessions();
      return const AgentLeaseClosed();
    });
    runtime = CompletionAgentRuntime(
      allocateHandle: _allocate,
      client: client,
      sessions: sessions,
      planner: planner,
      options: AgentRuntimeOptions(
        modelId: 'test/model',
        contextWindow: contextWindow,
        maxAgents: maxAgents,
        supportsImages: vision,
        exactAdmission: vision,
      ),
    );
    runtime.pool.listen(snapshots.add);
  }

  var _nextAgent = 1;
  AgentHandle _allocate(AgentKind kind, String? label) => AgentHandle(
    id: '${kind.name}:${_nextAgent++}',
    kind: kind,
    label: label,
  );

  final int _contextWindow;

  /// Whether reports reserve each subagent's claim out of the primary's
  /// share, the way a shared local context does.
  final bool reservesSubagentClaims;
  final client = _MockCompletionClient();
  final sessions = _MockAgentSessions();
  final reports = StreamController<AgentPoolReport>.broadcast();
  final List<AgentIdentity> openSessions = [];
  late final CompletionAgentRuntime runtime;
  final List<ContextPoolSnapshot> snapshots = [];
  final List<CompletionRequest> requests = [];
  final List<CancellationToken> tokens = [];
  final List<LaunchPermit> permits = [];

  /// Serves the given streams to successive completions, in order.
  void serve(List<Stream<CompletionEvent>> streams) {
    final queue = List.of(streams);
    when(
      () => client.complete(
        any(),
        cancellationToken: any(named: 'cancellationToken'),
        permit: any(named: 'permit'),
      ),
    ).thenAnswer((invocation) {
      requests.add(invocation.positionalArguments.single as CompletionRequest);
      final permit = invocation.namedArguments[#permit] as LaunchPermit;
      permits.add(permit);
      if (!permit.consume()) {
        return Stream.value(
          const CompletionFailed(
            CompletionFailure(
              kind: CompletionFailureKind.cancelled,
              message: 'Permit refused.',
            ),
          ),
        );
      }
      tokens.add(
        invocation.namedArguments[#cancellationToken] as CancellationToken,
      );
      return queue.removeAt(0);
    });
  }

  int _claimFor(AgentIdentity agent) =>
      agent.kind == AgentIdentityKind.primary ? 0 : _contextWindow;

  void reportOpenSessions() => reports.add(
    AgentPoolReport(
      contextSize: _contextWindow,
      reservedTokens: reservesSubagentClaims
          ? openSessions
                .where((agent) => agent.kind == AgentIdentityKind.subagent)
                .fold(0, (total, agent) => total + _claimFor(agent))
          : 0,
      agents: [
        for (final agent in openSessions)
          AgentPoolEntry(agent: agent, claimedTokens: _claimFor(agent)),
      ],
    ),
  );

  void serveReplies(List<List<CompletionEvent>> replies) =>
      serve([for (final reply in replies) Stream.fromIterable(reply)]);

  Future<_Started> startPrimary({AgentConfig? agentConfig}) async {
    final result = await runtime.startPrimary(
      config: agentConfig ?? config(),
    );
    return _Started((result as StartPrimaryStarted).agent);
  }

  Future<_Started> startSubagent({String? label}) async {
    final result = await runtime.startSubagent(
      config: config(),
      label: label,
    );
    return _Started((result as StartSubagentStarted).agent);
  }
}

final class _Started {
  _Started(this.agent) {
    agent.events.listen(events.add);
  }

  final Agent agent;
  AgentToolsRequested get tools => events.whereType<AgentToolsRequested>().last;
  ToolReply get reply => _reply(tools.toolCalls.single.id);
  Future<bool> acknowledge() => agent.acknowledgeCheckpoint(
    events.whereType<AgentCheckpointRequested>().last.stepId,
  );
  final List<AgentRuntimeEvent> events = [];

  List<Type> get eventTypes =>
      events.map((event) => event.runtimeType).toList();

  bool get completed => events.any((event) => event is AgentCompleted);
}

Matcher _rejected<TResult extends Object>(AgentRuntimeRejectionReason reason) =>
    isA<TResult>().having(_reasonOf, 'reason', reason);

AgentRuntimeRejectionReason? _reasonOf(Object result) => switch (result) {
  StartPrimaryRejected(:final reason) ||
  StartSubagentRejected(:final reason) ||
  RunRejected(:final reason) ||
  SubmitToolResultsRejected(:final reason) ||
  SubmitCompactionPromptRejected(:final reason) ||
  CancelRejected(:final reason) ||
  InterruptionRejected(:final reason) ||
  DisposeAgentRejected(:final reason) => reason,
  _ => null,
};

class _Reader extends Mock implements SnapshotReader {}

const _ref = ImageRef(digest: 'test', mediaType: 'image/jpeg', byteCount: 3);

TranscriptEntry _picture([int count = 1]) => toolEntry(
  ToolCallSucceeded.withImages(
    callId: 'image',
    toolName: 'view_image',
    content: 'cat.jpg',
    images: List.filled(count, _ref),
  ),
);

void main() {
  group('submission', () {
    const full = CompletionFailed(
      CompletionFailure(
        kind: CompletionFailureKind.contextLengthExceeded,
        message: 'full',
      ),
    );
    late _MockContext context;
    late TranscriptEntry extra;
    late Transcript base;

    setUpAll(() => registerFallbackValue(const <TranscriptEntryId>[]));

    setUp(() {
      extra = userEntry('extra');
      base = transcriptOf([userEntry('required')]);
      context = _context();
      when(() => context.pending(any())).thenReturn([extra]);
    });

    test(
      'acknowledges just the planned batch before the first delta',
      () async {
        final stream = StreamController<CompletionEvent>();
        final harness = _Harness()..serve([stream.stream]);
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        expect(
          (harness.requests.single.messages.last as CompletionUserMessage).text,
          'extra',
        );
        expect(started.eventTypes, [AgentStarted, AgentStepStarted]);
        verifyNever(() => context.accept(any()));
        when(() => context.pending(any())).thenReturn([userEntry('newer')]);
        stream
          ..add(const CompletionTextDelta('hi'))
          ..add(const CompletionTextDelta('!'))
          ..add(_finished);
        await stream.close();
        await pumpEventQueue();
        final accepted =
            verify(() => context.accept(captureAny())).captured.single
                as List<TranscriptEntry>;
        expect(accepted.single.id, extra.id);
        expect(started.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentTextDelta,
          AgentTextDelta,
          AgentCompleted,
        ]);
        final done = started.events.last as AgentCompleted;
        expect(
          done.transcript.entries.map((entry) => entry.id),
          isNot(contains(extra.id)),
        );
        expect(done.transcript.entries.last.role, Role.assistant);
        expect(base.entries, hasLength(1));
      },
    );

    for (final stop in ['cancel', 'interrupt', 'refuse', 'error', 'accept']) {
      test(
        'preserves stream order during acknowledgment until $stop',
        () async {
          final waiting = Completer<bool>();
          when(() => context.accept(any())).thenAnswer((_) => waiting.future);
          final stream = StreamController<CompletionEvent>();
          final harness = _Harness()..serve([stream.stream]);
          final started = await harness.startPrimary();
          await started.agent.run(base, context: context);
          await pumpEventQueue();
          stream
            ..add(const CompletionTextDelta('first'))
            ..add(const CompletionTextDelta('second'))
            ..addError(StateError('stream error'));
          final done = stream.close();
          await pumpEventQueue();
          expect(stream.isPaused, isTrue);
          expect(started.eventTypes, [AgentStarted, AgentStepStarted]);
          verify(() => context.accept([extra])).called(1);
          switch (stop) {
            case 'cancel':
              await started.agent.cancel();
              waiting.complete(true);
            case 'interrupt':
              await started.agent.interrupt();
              waiting.complete(true);
            case 'error':
              waiting.completeError(StateError('failed save'));
            case 'refuse':
            case 'accept':
              waiting.complete(stop == 'accept');
          }
          await done;
          await pumpEventQueue();
          expect(started.eventTypes, [
            AgentStarted,
            AgentStepStarted,
            if (stop == 'accept') ...[
              AgentTextDelta,
              AgentTextDelta,
            ],
            switch (stop) {
              'cancel' => AgentCancelled,
              'interrupt' => AgentCheckpointRequested,
              _ => AgentFailed,
            },
          ]);
          expect(
            started.events.whereType<AgentTextDelta>().map(
              (delta) => delta.text,
            ),
            stop == 'accept' ? ['first', 'second'] : isEmpty,
          );
        },
      );
    }

    test(
      'a withdrawn measurement cannot dispatch or accept a candidate',
      () async {
        final measurer = _MockMeasurer();
        final harness = _Harness(
          planner: SubmissionPlanner(measurer: measurer),
        );
        when(() => context.launch(any())).thenReturn(false);
        when(
          () => measurer.measure(
            any(),
            cancellationToken: any(named: 'cancellationToken'),
            permit: any(named: 'permit'),
          ),
        ).thenAnswer((call) async {
          final permit = call.namedArguments[#permit] as LaunchPermit;
          expect(permit.consume(), isFalse);
          return const MeasurementUnavailable();
        });
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        verify(() => context.launch([extra])).called(1);
        verifyNever(() => context.accept(any()));
        verifyZeroInteractions(harness.client);
        expect(started.eventTypes.last, AgentCancelled);
      },
    );

    test(
      'a required-only retry resamples live facts without journaling them',
      () async {
        final harness = _Harness()
          ..serveReplies([
            [full],
            _textReply('done'),
          ]);
        final required = context.requirements(const []);
        var count = 0;
        when(() => context.requirements(any())).thenAnswer((_) {
          when(
            () => required.messages,
          ).thenReturn([if (++count > 2) 'new' else 'old']);
          return required;
        });
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        final prompts = harness.requests.map(
          (request) => request.messages
              .whereType<CompletionUserMessage>()
              .map((message) => message.text)
              .toList(),
        );
        expect(prompts, [
          ['required', 'extra', 'old'],
          ['required', 'new'],
        ]);
        verifyNever(() => context.accept(any()));
        final done = started.events.last as AgentCompleted;
        expect(done.transcript.entries, hasLength(2));
        expect(done.transcript.entries.first, base.entries.first);
        expect(
          done.transcript.entries.last.blocks
              .whereType<TranscriptParagraphBlock>()
              .single
              .text,
          'done',
        );
      },
    );

    test(
      'a revoked required input stops transmission after planning',
      () async {
        final harness = _Harness()..serveReplies([_textReply('unreachable')]);
        final required = context.requirements(const []);
        when(() => required.current).thenReturn(false);
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        expect(harness.permits.single.refused, isTrue);
        verifyNever(() => context.accept(any()));
      },
    );

    test(
      'a fresh permit is consumed for each required-only fallback',
      () async {
        final harness = _Harness()
          ..serveReplies([
            [full],
          ]);
        when(() => context.launch(any())).thenAnswer(
          (call) => (call.positionalArguments.single as List).isNotEmpty,
        );
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        verifyInOrder([
          () => context.launch([extra]),
          () => context.launch(const []),
        ]);
        expect(harness.permits.first, isNot(same(harness.permits.last)));
        expect(harness.permits.last.refused, isTrue);
        verifyNever(() => context.accept(any()));
        expect(started.events.whereType<AgentTextDelta>(), isEmpty);
      },
    );

    test(
      'defers a measured overflow, then replans after tool results',
      () async {
        final measurer = _MockMeasurer();
        final harness = _Harness(planner: SubmissionPlanner(measurer: measurer))
          ..serveReplies([_toolReply, _textReply('done')]);
        final measured = <CompletionRequest>[];
        when(
          () => measurer.measure(
            any(),
            cancellationToken: any(named: 'cancellationToken'),
            permit: any(named: 'permit'),
          ),
        ).thenAnswer((invocation) async {
          measured.add(
            invocation.positionalArguments.single as CompletionRequest,
          );
          return ExactTokenCount(measured.length == 1 ? 1000 : 30);
        });
        final started = await harness.startPrimary(
          agentConfig: config(tools: [tool('echo')]),
        );
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        expect(harness.requests.single.messages, hasLength(2));
        verifyNever(() => context.accept(any()));
        when(() => context.admit(any())).thenAnswer(
          (_) async => StepAdmitted([userEntry('also')]),
        );
        await started.agent.submitToolResults([
          started.reply,
        ], stepId: started.tools.entry.id);
        await pumpEventQueue();
        expect(measured, hasLength(2));
        expect(harness.requests.last, same(measured.last));
        expect(measured.last.messages[3], isA<CompletionToolResultMessage>());
        expect(
          measured.last.messages.whereType<CompletionUserMessage>().map(
            (m) => m.text,
          ),
          ['required', 'also', 'extra'],
        );
        verify(() => context.accept([extra])).called(1);
        expect(started.completed, isTrue);
      },
    );

    test(
      'a context refusal retries the frozen required request only once',
      () async {
        final harness = _Harness()
          ..serveReplies([
            [full],
            [full],
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        expect(harness.requests.map((r) => r.messages.length), [3, 2]);
        expect(
          harness.requests.last.messages.last,
          same(harness.requests.first.messages[1]),
        );
        expect(harness.tokens.first.isCancellationRequested, isTrue);
        verify(() => context.pending(any())).called(1);
        verifyNever(() => context.accept(any()));
        expect(started.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentFailed,
        ]);
      },
    );

    test(
      'required-only retry reuses images without a second lookup',
      () async {
        final reader = _Reader();
        final image = PromptImage(Uint8List.fromList([255, 216, 255]));
        when(() => reader.read(_ref)).thenAnswer((_) async => ImageRead(image));
        final harness = _Harness(vision: true)
          ..serveReplies([
            [full],
            _textReply('done'),
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(
          transcriptOf([_picture()]),
          context: context,
          snapshots: reader,
        );
        await pumpEventQueue();
        expect(harness.requests, hasLength(2));
        expect(harness.requests.last.hasImages, isTrue);
        verify(() => reader.read(_ref)).called(1);
        verifyNever(() => context.accept(any()));
        expect(started.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentTextDelta,
          AgentTelemetryUpdated,
          AgentCompleted,
        ]);
      },
    );

    test('image recovery never reintroduces a rejected batch', () async {
      final reader = _Reader();
      final image = PromptImage(Uint8List.fromList([255, 216, 255]));
      when(() => reader.read(_ref)).thenAnswer((_) async => ImageRead(image));
      final harness = _Harness(vision: true)
        ..serveReplies([
          [full],
          [
            const CompletionFailed(
              CompletionFailure(
                kind: CompletionFailureKind.contextLengthExceeded,
                message: 'still full',
                promptTokens: 1000,
                effectiveLimit: 1000,
              ),
            ),
          ],
          _textReply('done'),
        ]);
      final started = await harness.startPrimary();
      await started.agent.run(
        transcriptOf([_picture()]),
        context: context,
        snapshots: reader,
      );
      await pumpEventQueue();
      expect(harness.requests.map((r) => r.messages.length), [3, 2, 2]);
      expect(harness.requests.map((r) => r.hasImages), [true, true, false]);
      verify(() => context.pending(any())).called(1);
      verifyNever(() => context.accept(any()));
      expect(started.completed, isTrue);
    });

    test(
      'compaction waits for required rejection and excludes optional input',
      () async {
        const rejected = CompletionFailed(
          CompletionFailure(
            kind: CompletionFailureKind.contextLengthExceeded,
            message: 'full',
            promptTokens: 800,
            effectiveLimit: 1000,
          ),
        );
        final harness = _Harness(vision: true)
          ..serveReplies([
            [full],
            [rejected],
            _textReply('summary'),
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(
          transcriptOf([
            userEntry('old'),
            assistantEntry(text: 'ok'),
            userEntry('question'),
          ]),
          context: context,
        );
        await pumpEventQueue();
        expect(harness.requests, hasLength(2));
        expect(
          started.events
              .whereType<AgentCompactionStarted>()
              .single
              .tokensBefore,
          800,
        );
        await started.agent.submitCompactionPrompt(compactionContent);
        await pumpEventQueue();
        expect(harness.requests.last.messages, hasLength(2));
        expect(
          (harness.requests.last.messages.last as CompletionUserMessage).text,
          isNot(contains('extra')),
        );
        verify(() => context.pending(any())).called(1);
        verifyNever(() => context.accept(any()));
        expect(started.eventTypes.last, AgentCheckpointRequested);
      },
    );

    test(
      'compaction and tool continuation reacquire optional context',
      () async {
        final old = userEntry('old');
        final question = userEntry('question');
        final windows = <List<TranscriptEntryId>>[];
        final fresh = userEntry('current');
        when(() => context.pending(any())).thenAnswer((call) {
          final ids =
              call.positionalArguments.single as Iterable<TranscriptEntryId>;
          windows.add(ids.toList());
          return switch (windows.length) {
            1 => [extra],
            2 => [],
            _ => [fresh],
          };
        });
        final harness = _Harness(vision: true)
          ..serveReplies([
            _toolReply,
            [
              const CompletionFailed(
                CompletionFailure(
                  kind: CompletionFailureKind.contextLengthExceeded,
                  message: 'full',
                  promptTokens: 800,
                  effectiveLimit: 1000,
                ),
              ),
            ],
            _textReply('summary'),
            _textReply('done'),
          ]);
        final started = await harness.startPrimary(
          agentConfig: config(tools: [tool('echo')]),
        );
        await started.agent.run(
          transcriptOf([old, assistantEntry(text: 'ok'), question]),
          context: context,
        );
        await pumpEventQueue();
        await started.agent.submitToolResults([
          started.reply,
        ], stepId: started.tools.entry.id);
        await pumpEventQueue();
        expect(started.eventTypes.last, AgentNeedsCompactionPrompt);
        await started.agent.submitCompactionPrompt(compactionContent);
        await pumpEventQueue();
        expect(windows, hasLength(2));
        expect(windows.last, containsAll([old.id, question.id]));
        expect(windows.last, isNot(contains(extra.id)));
        expect(started.eventTypes.last, AgentCheckpointRequested);
        await started.acknowledge();
        await pumpEventQueue();
        expect(windows, hasLength(3));
        expect(windows.last, isNot(contains(old.id)));
        expect(windows.last, contains(question.id));
        expect(windows.last, isNot(contains(extra.id)));
        for (final request in harness.requests.skip(1)) {
          for (final message
              in request.messages.whereType<CompletionUserMessage>()) {
            expect(message.text, isNot(contains('extra')));
          }
        }
        expect(
          harness.requests.last.messages
              .whereType<CompletionUserMessage>()
              .where((message) => message.text == 'current'),
          hasLength(1),
        );
        verifyInOrder([
          () => context.accept([extra]),
          () => context.accept([fresh]),
        ]);
        expect(started.completed, isTrue);
      },
    );

    test(
      'an unrelated bad request cannot retry or acknowledge the batch',
      () async {
        final harness = _Harness()
          ..serveReplies([
            [
              const CompletionFailed(
                CompletionFailure(
                  kind: CompletionFailureKind.badRequest,
                  message: 'context_length_exceeded',
                ),
              ),
            ],
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        expect(started.eventTypes.last, AgentFailed);
        expect(harness.requests, hasLength(1));
        verifyNever(() => context.accept(any()));
      },
    );

    for (final signal in <CompletionEvent>[
      const CompletionPrefillProgressed(total: 20, processed: 1),
      const CompletionToolCallStarted(name: 'echo'),
      const CompletionReasoningDelta('thinking'),
      const CompletionTextDelta('hi'),
      _usage,
      _finished,
    ]) {
      test('never replays after ${signal.runtimeType}', () async {
        final harness = _Harness()
          ..serveReplies([
            [signal, full],
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        await pumpEventQueue();
        expect(harness.requests, hasLength(1));
        expect(started.eventTypes.last, AgentFailed);
        verify(() => context.accept([extra])).called(1);
      });
    }

    for (final stop in ['interrupt', 'cancel', 'dispose']) {
      test('$stop abandons a late plan without opening its stream', () async {
        final planner = _MockPlanner();
        final harness = _Harness(planner: planner);
        final pending = Completer<SubmissionPlanningResult>();
        late CancellationToken token;
        late LaunchPermit permit;
        late CompletionRequest request;
        when(
          () => planner.plan(
            any(),
            contextWindow: 1000,
            cancellationToken: any(named: 'cancellationToken'),
            permit: any(named: 'permit'),
            requirements: any(named: 'requirements'),
            optionalEntries: [extra],
          ),
        ).thenAnswer((call) {
          token = call.namedArguments[#cancellationToken] as CancellationToken;
          permit = call.namedArguments[#permit] as LaunchPermit;
          request = call.positionalArguments.single as CompletionRequest;
          return pending.future;
        });
        final started = await harness.startPrimary();
        await started.agent.run(base, context: context);
        expect(token.isCancellationRequested, isFalse);
        switch (stop) {
          case 'interrupt':
            expect(
              await started.agent.interrupt(),
              const InterruptionAccepted(),
            );
          case 'cancel':
            await started.agent.cancel();
          case 'dispose':
            await harness.runtime.dispose();
        }
        expect(token.isCancellationRequested, isTrue);
        expect(permit.consume(), isFalse);
        verifyNever(() => context.launch(any()));
        pending.complete(
          SubmissionPlan(
            request: request,
            requiredRequest: request,
            includedEntries: [extra],
            candidateMeasurement: const MeasurementUnavailable(),
            budget: SubmissionBudget(request, contextLimit: 1000),
          ),
        );
        await pumpEventQueue();
        verifyZeroInteractions(harness.client);
        verifyNever(() => context.accept(any()));
        expect(started.eventTypes.last, switch (stop) {
          'interrupt' => AgentCheckpointRequested,
          'cancel' => AgentCancelled,
          _ => AgentEnded,
        });
      });
    }

    test('a failed plan ends safely without echoing prompt content', () async {
      final planner = _MockPlanner();
      final harness = _Harness(planner: planner);
      when(
        () => planner.plan(
          any(),
          contextWindow: 1000,
          cancellationToken: any(named: 'cancellationToken'),
          permit: any(named: 'permit'),
          requirements: any(named: 'requirements'),
          optionalEntries: [extra],
        ),
      ).thenThrow(StateError('private prompt'));
      final started = await harness.startPrimary();
      await started.agent.run(base, context: context);
      await pumpEventQueue();
      final failure = started.events.last as AgentFailed;
      expect(failure.message, isNot(contains('private prompt')));
      verifyZeroInteractions(harness.client);
      verifyNever(() => context.accept(any()));
    });

    test('cancellation before admission keeps the batch pending', () async {
      final stream = StreamController<CompletionEvent>();
      final harness = _Harness()..serve([stream.stream]);
      final started = await harness.startPrimary();
      await started.agent.run(base, context: context);
      await pumpEventQueue();
      expect(harness.requests, hasLength(1));
      await started.agent.cancel();
      await stream.close();
      await pumpEventQueue();
      final cancelled = started.events.last as AgentCancelled;
      expect(cancelled.transcript.entries, base.entries);
      verifyNever(() => context.accept(any()));
    });

    test('an independently cancelled plan ends the turn', () async {
      final planner = _MockPlanner();
      final harness = _Harness(planner: planner);
      when(
        () => planner.plan(
          any(),
          contextWindow: 1000,
          cancellationToken: any(named: 'cancellationToken'),
          permit: any(named: 'permit'),
          requirements: any(named: 'requirements'),
          optionalEntries: [extra],
        ),
      ).thenAnswer((_) async => const SubmissionPlanningCancelled());
      final started = await harness.startPrimary();
      await started.agent.run(base, context: context);
      await pumpEventQueue();
      expect(started.eventTypes.last, AgentCancelled);
      verifyZeroInteractions(harness.client);
      verifyNever(() => context.accept(any()));
    });
  });

  group('snapshots', () {
    final image = PromptImage(Uint8List.fromList([255, 216, 255]));
    test('text requests and folded history never open snapshots', () async {
      final reader = _Reader();
      for (final vision in [true, false]) {
        final harness = _Harness(vision: vision)
          ..serveReplies([_textReply('done')]);
        final started = await harness.startPrimary();
        await started.agent.run(
          transcriptOf([
            _picture(),
            if (vision) summaryEntry('folded'),
            userEntry('hi'),
          ]),
          snapshots: reader,
        );
        await pumpEventQueue();
        final tools = harness.requests.single.messages
            .whereType<CompletionToolResultMessage>();
        if (vision) {
          expect(tools, isEmpty);
        } else {
          expect(tools.single.content, contains('text-only'));
        }
      }
      verifyNever(() => reader.read(_ref));
    });
    test(
      'marks missing snapshots and keeps usable ones in order',
      () async {
        final reader = _Reader();
        final reads = <ReadImageResult>[
          ImageRead(image),
          const ImageUnavailable(),
          ImageRead(image),
        ];
        when(
          () => reader.read(_ref),
        ).thenAnswer((_) async => reads.removeAt(0));
        final harness = _Harness(vision: true)
          ..serveReplies([_textReply('done')]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([_picture(3)]), snapshots: reader);
        await pumpEventQueue();
        final message = harness.requests.single.messages
            .whereType<CompletionToolResultMessage>()
            .single;
        expect(message.toolCallId, 'image');
        expect(message.parts, [
          isA<PromptText>(),
          image,
          isA<PromptText>().having(
            (p) => p.text,
            'text',
            contains('unavailable'),
          ),
          image,
        ]);
        expect(
          started.events.whereType<AgentImageNotice>().single.message,
          contains('cat.jpg'),
        );
      },
    );
    test(
      'keeps eight repeated images and reports the ninth without reading it',
      () async {
        final reader = _Reader();
        when(() => reader.read(_ref)).thenAnswer((_) async => ImageRead(image));
        final harness = _Harness(vision: true)
          ..serveReplies([_textReply('done')]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([_picture(9)]), snapshots: reader);
        await pumpEventQueue();
        verify(() => reader.read(_ref)).called(8);
        expect(
          started.events.whereType<AgentImageNotice>().single.message,
          contains('image 9'),
        );
        expect(harness.requests, hasLength(1));
      },
    );
    test(
      'asks to compact when older pictures take slots from the new batch',
      () async {
        final reader = _Reader();
        when(() => reader.read(_ref)).thenAnswer((_) async => ImageRead(image));
        final harness = _Harness(vision: true);
        final started = await harness.startPrimary();
        await started.agent.run(
          transcriptOf([
            _picture(),
            assistantEntry(text: 'ok'),
            userEntry('look'),
            assistantEntry(),
            _picture(8),
          ]),
          snapshots: reader,
        );
        await pumpEventQueue();
        expect(started.eventTypes.last, AgentNeedsCompactionPrompt);
        expect(harness.requests, isEmpty);
      },
    );
    test(
      'compacts if a previous image exhausts the native pixel budget',
      () async {
        final reader = _Reader();
        when(() => reader.read(_ref)).thenAnswer((_) async => ImageRead(image));
        final harness = _Harness(vision: true)
          ..serveReplies([
            [
              const CompletionFailed(
                CompletionFailure(
                  kind: CompletionFailureKind.badRequest,
                  message: 'too large',
                  image: ImageRejection(1, ImageRejectionKind.budget),
                ),
              ),
            ],
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(
          transcriptOf([
            _picture(),
            assistantEntry(text: 'ok'),
            userEntry('look'),
            assistantEntry(),
            _picture(),
          ]),
          snapshots: reader,
        );
        await pumpEventQueue();
        expect(started.eventTypes.last, AgentNeedsCompactionPrompt);
        expect(harness.requests, hasLength(1));
      },
    );
    test(
      'retains fitting images when the newest batch alone exceeds context',
      () async {
        final reader = _Reader();
        when(() => reader.read(_ref)).thenAnswer((_) async => ImageRead(image));
        const tooLarge = CompletionFailed(
          CompletionFailure(
            kind: CompletionFailureKind.contextLengthExceeded,
            message: 'too large',
            promptTokens: 1000,
            effectiveLimit: 1000,
          ),
        );
        final harness = _Harness(vision: true)
          ..serveReplies([
            [tooLarge],
            [tooLarge],
            _textReply('done'),
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([_picture(3)]), snapshots: reader);
        await pumpEventQueue();
        expect(
          harness.requests.map(
            (request) => (request.messages.last as CompletionToolResultMessage)
                .parts
                .whereType<PromptImage>()
                .length,
          ),
          [3, 2, 1],
        );
        final last =
            harness.requests.last.messages.last as CompletionToolResultMessage;
        expect(
          (last.parts.last as PromptText).text,
          contains('remaining context'),
        );
        expect(started.events.whereType<AgentImageNotice>(), hasLength(2));
        expect(started.eventTypes.last, AgentCompleted);
      },
    );
    test(
      'omits only a rejected occurrence and retries before generation',
      () async {
        final reader = _Reader();
        when(() => reader.read(_ref)).thenAnswer((_) async => ImageRead(image));
        final harness = _Harness(vision: true)
          ..serveReplies([
            [
              const CompletionFailed(
                CompletionFailure(
                  kind: CompletionFailureKind.badRequest,
                  message: 'broken',
                  image: ImageRejection(1, ImageRejectionKind.invalid),
                ),
              ),
            ],
            _textReply('done'),
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([_picture(3)]), snapshots: reader);
        await pumpEventQueue();
        expect(harness.requests, hasLength(2));
        final reply =
            harness.requests.last.messages.last as CompletionToolResultMessage;
        expect(reply.parts, [
          isA<PromptText>(),
          image,
          isA<PromptText>().having((p) => p.text, 'text', contains('broken')),
          image,
        ]);
        expect(started.eventTypes.last, AgentCompleted);
      },
    );
    for (final interrupt in [false, true]) {
      test(
        'discards late reads on ${interrupt ? 'interruption' : 'cancellation'}',
        () async {
          final reader = _Reader();
          final read = Completer<ReadImageResult>();
          when(() => reader.read(_ref)).thenAnswer((_) => read.future);
          final harness = _Harness(vision: true)
            ..serveReplies([_textReply('fresh')]);
          final started = await harness.startPrimary();
          await started.agent.run(
            transcriptOf([_picture(2)]),
            snapshots: reader,
          );
          if (interrupt) {
            await started.agent.interrupt();
            await pumpEventQueue();
            expect(started.eventTypes.last, AgentCheckpointRequested);
          }
          await started.agent.cancel();
          await started.agent.run(transcriptOf([userEntry('fresh')]));
          read.complete(ImageRead(image));
          await pumpEventQueue();
          verify(() => reader.read(_ref)).called(1);
          expect(
            harness.requests.single.messages.last,
            isA<CompletionUserMessage>(),
          );
        },
      );
    }
  });
  group('CompletionAgentRuntime', () {
    group('starting agents', () {
      test(
        'registers a primary and then subagents with numbered ids',
        () async {
          final harness = _Harness();

          final primary = await harness.startPrimary();
          final helper = await harness.startSubagent(label: 'helper');

          expect(primary.agent.handle.id, 'primary:1');
          expect(primary.agent.kind, AgentKind.primary);
          expect(primary.agent.label, isNull);
          expect(helper.agent.handle.id, 'subagent:2');
          expect(helper.agent.kind, AgentKind.subagent);
          expect(helper.agent.label, 'helper');
          expect(harness.runtime.maxAgents, 4);
          expect(harness.runtime.contextWindow, 1000);
        },
      );

      test('opens a session per agent, naming it to the endpoint', () async {
        final harness = _Harness();

        await harness.startPrimary();
        await harness.startSubagent(label: 'helper');

        verifyInOrder([
          () => harness.sessions.open(_primaryIdentity),
          () => harness.sessions.open(_helperIdentity),
        ]);
      });

      test('emits nothing until the endpoint reports its pool', () async {
        final harness = _Harness();
        when(
          () => harness.sessions.open(any()),
        ).thenAnswer((_) async => const AgentSessionOpened(claimedTokens: 0));

        await harness.startPrimary();
        await pumpEventQueue();

        expect(harness.snapshots, isEmpty);
      });

      test('leaves out agents the endpoint has not reported yet', () async {
        final harness = _Harness();
        when(
          () => harness.sessions.open(any()),
        ).thenAnswer((_) async => const AgentSessionOpened(claimedTokens: 0));
        harness.reports.add(
          const AgentPoolReport(
            contextSize: 4096,
            reservedTokens: 0,
            agents: [],
          ),
        );
        await pumpEventQueue();

        await harness.startPrimary();
        await pumpEventQueue();

        expect(harness.snapshots.single.leases, isEmpty);
      });

      test('reads context, reservations and claims from the report', () async {
        final harness = _Harness();
        final primary = await harness.startPrimary();
        final helper = await harness.startSubagent();

        harness.reports.add(
          const AgentPoolReport(
            contextSize: 8192,
            reservedTokens: 2048,
            agents: [
              AgentPoolEntry(agent: _primaryIdentity, claimedTokens: 6144),
              AgentPoolEntry(agent: _helperIdentity, claimedTokens: 2048),
            ],
          ),
        );
        await pumpEventQueue();

        expect(
          harness.snapshots.last,
          ContextPoolSnapshot(
            contextSize: 8192,
            reservedClaims: 2048,
            leases: [
              PoolLeaseOccupancy(
                handle: primary.agent.handle,
                residentTokens: 0,
                claimTokens: 6144,
              ),
              PoolLeaseOccupancy(
                handle: helper.agent.handle,
                residentTokens: 0,
                claimTokens: 2048,
              ),
            ],
          ),
        );
      });

      test('prefers what the endpoint says an agent holds', () async {
        final harness = _Harness()..serveReplies([_textReply('hello')]);
        final primary = await harness.startPrimary();
        await primary.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();

        harness.reports.add(
          const AgentPoolReport(
            contextSize: 8192,
            reservedTokens: 0,
            agents: [
              AgentPoolEntry(
                agent: _primaryIdentity,
                claimedTokens: 0,
                usedTokens: 75,
              ),
            ],
          ),
        );
        await pumpEventQueue();

        expect(harness.snapshots.last.leases.single.residentTokens, 75);
      });

      test('rejects an agent the endpoint has no session for', () async {
        final harness = _Harness();
        await harness.startPrimary();
        when(
          () => harness.sessions.open(any()),
        ).thenAnswer((_) async => const AgentSessionNoCapacity());

        final result = await harness.runtime.startSubagent(config: config());

        expect(
          result,
          _rejected<StartSubagentRejected>(
            AgentRuntimeRejectionReason.noSequenceCapacity,
          ),
        );
      });

      test('rejects an agent the endpoint could not be asked about', () async {
        final harness = _Harness();
        when(() => harness.sessions.open(any())).thenAnswer(
          (_) async => const AgentSessionFailed(message: 'unreachable'),
        );

        final result = await harness.runtime.startPrimary(config: config());

        expect(
          result,
          _rejected<StartPrimaryRejected>(
            AgentRuntimeRejectionReason.schedulerFailure,
          ),
        );
        verifyNever(() => harness.sessions.close(any()));
      });

      test('rejects an agent the endpoint has no context for', () async {
        final harness = _Harness();
        when(
          () => harness.sessions.open(any()),
        ).thenAnswer((_) async => const AgentSessionInsufficientClaim());

        final result = await harness.runtime.startPrimary(config: config());

        expect(
          result,
          _rejected<StartPrimaryRejected>(
            AgentRuntimeRejectionReason.insufficientClaimSpace,
          ),
        );
        verifyNever(() => harness.sessions.close(any()));
        expect(
          await harness.runtime.startSubagent(config: config()),
          _rejected<StartSubagentRejected>(
            AgentRuntimeRejectionReason.primaryAgentRequired,
          ),
        );
      });

      test(
        'releases a session opened while the runtime was disposed',
        () async {
          final harness = _Harness();
          final opened = Completer<AgentSessionResult>();
          when(
            () => harness.sessions.open(any()),
          ).thenAnswer((_) => opened.future);

          final pending = harness.runtime.startPrimary(config: config());
          final disposing = harness.runtime.dispose();
          opened.complete(const AgentSessionOpened(claimedTokens: 0));
          expect(await disposing, isA<DisposeRuntimeSucceeded>());

          expect(
            await pending,
            _rejected<StartPrimaryRejected>(
              AgentRuntimeRejectionReason.disposed,
            ),
          );
          verify(() => harness.sessions.close(_primaryIdentity)).called(1);
        },
      );

      test('admits one primary when two race for a session', () async {
        final harness = _Harness();

        final results = await Future.wait([
          harness.runtime.startPrimary(config: config()),
          harness.runtime.startPrimary(config: config()),
        ]);

        expect(results.first, isA<StartPrimaryStarted>());
        expect(
          results.last,
          _rejected<StartPrimaryRejected>(
            AgentRuntimeRejectionReason.primaryAgentAlreadyCreated,
          ),
        );
        verify(() => harness.sessions.open(any())).called(1);
        verifyNever(() => harness.sessions.close(any()));
      });

      test('emits a pool snapshot each time the pool changes', () async {
        final harness = _Harness();

        final primary = await harness.startPrimary();
        final helper = await harness.startSubagent();
        await pumpEventQueue();

        expect(
          harness.snapshots.map((snapshot) => snapshot.leases.length),
          [0, 1, 2],
        );
        final snapshot = harness.snapshots.last;
        expect(snapshot.contextSize, 1000);
        expect(snapshot.reservedClaims, 0);
        expect(snapshot.leases, [
          PoolLeaseOccupancy(
            handle: primary.agent.handle,
            residentTokens: 0,
            claimTokens: 0,
          ),
          PoolLeaseOccupancy(
            handle: helper.agent.handle,
            residentTokens: 0,
            claimTokens: 1000,
          ),
        ]);
      });

      test('rejects a second primary', () async {
        final harness = _Harness();
        await harness.startPrimary();

        final result = await harness.runtime.startPrimary(config: config());

        expect(
          result,
          _rejected<StartPrimaryRejected>(
            AgentRuntimeRejectionReason.primaryAgentAlreadyCreated,
          ),
        );
      });

      test('rejects a subagent without a primary', () async {
        final harness = _Harness();

        final result = await harness.runtime.startSubagent(config: config());

        expect(
          result,
          _rejected<StartSubagentRejected>(
            AgentRuntimeRejectionReason.primaryAgentRequired,
          ),
        );
      });

      test('rejects invalid configs', () async {
        final harness = _Harness();

        final result = await harness.runtime.startPrimary(
          config: config(reasoningMode: ''),
        );

        expect(
          result,
          _rejected<StartPrimaryRejected>(
            AgentRuntimeRejectionReason.invalidConfig,
          ),
        );
      });

      test('rejects agents beyond the cap', () async {
        final harness = _Harness(maxAgents: 2);
        await harness.startPrimary();
        await harness.startSubagent();

        final result = await harness.runtime.startSubagent(config: config());

        expect(
          result,
          _rejected<StartSubagentRejected>(
            AgentRuntimeRejectionReason.agentCapacityReached,
          ),
        );
      });

      test('rejects everything once disposed', () async {
        final harness = _Harness();
        await harness.runtime.dispose();

        expect(
          await harness.runtime.startPrimary(config: config()),
          _rejected<StartPrimaryRejected>(AgentRuntimeRejectionReason.disposed),
        );
        expect(
          await harness.runtime.startSubagent(config: config()),
          _rejected<StartSubagentRejected>(
            AgentRuntimeRejectionReason.disposed,
          ),
        );
        expect(
          await harness.runtime.run(
            primaryHandle,
            transcriptOf([]),
            null,
            TurnGoal.respond,
          ),
          _rejected<RunRejected>(AgentRuntimeRejectionReason.disposed),
        );
        expect(
          await harness.runtime.submitToolResults(
            primaryHandle,
            const [],
            stepId: TranscriptEntryId.v7(),
          ),
          _rejected<SubmitToolResultsRejected>(
            AgentRuntimeRejectionReason.disposed,
          ),
        );
        expect(
          await harness.runtime.submitCompactionPrompt(
            primaryHandle,
            compactionContent,
          ),
          _rejected<SubmitCompactionPromptRejected>(
            AgentRuntimeRejectionReason.disposed,
          ),
        );
        expect(
          await harness.runtime.cancel(primaryHandle),
          _rejected<CancelRejected>(AgentRuntimeRejectionReason.disposed),
        );
        expect(
          await harness.runtime.disposeAgent(
            CompletionAgent(
              handle: primaryHandle,
              events: const Stream.empty(),
              host: harness.runtime,
            ),
          ),
          _rejected<DisposeAgentRejected>(AgentRuntimeRejectionReason.disposed),
        );
      });
    });

    group('running', () {
      test('streams a completion and reports events in order', () async {
        final harness = _Harness()..serveReplies([_textReply('hello')]);
        final started = await harness.startPrimary();

        final result = await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();

        expect(result, const RunAccepted());
        expect(started.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentTextDelta,
          AgentTelemetryUpdated,
          AgentCompleted,
        ]);
        final request = harness.requests.single;
        expect(request.model, 'test/model');
        expect(request.messages, hasLength(2));
        expect(harness.tokens.single, isNot(same(CancellationToken.none)));
        expect(harness.snapshots.last.leases.single.residentTokens, 60);
      });

      test('publishes what each completion cost', () async {
        final harness = _Harness()
          ..serveReplies([
            [
              const CompletionTextDelta('hi'),
              const CompletionUsageReported(
                promptTokens: 40,
                completionTokens: 20,
                cost: 0.03,
              ),
              _finished,
            ],
          ]);
        final charges = <double>[];
        harness.runtime.spend.listen(charges.add);
        final started = await harness.startPrimary();

        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();

        expect(charges, [0.03]);
      });

      test('accepts a new run after the previous turn completed', () async {
        final harness = _Harness()
          ..serveReplies([_textReply('one'), _textReply('two')]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();

        final result = await started.agent.run(
          transcriptOf([userEntry('again')]),
        );
        await pumpEventQueue();

        expect(result, const RunAccepted());
        expect(harness.requests, hasLength(2));
        expect(started.events.whereType<AgentCompleted>(), hasLength(2));
      });

      test('keeps a turn started before the previous teardown ran', () async {
        final harness = _Harness()
          ..serve([
            Stream.fromIterable(_textReply('one')),
            StreamController<CompletionEvent>().stream,
          ]);
        final started = await harness.startPrimary();
        started.agent.events.listen((event) {
          if (event is AgentCompleted) {
            unawaited(started.agent.run(transcriptOf([userEntry('again')])));
          }
        });

        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();

        expect(harness.requests, hasLength(2));
        expect(await started.agent.cancel(), const CancelAccepted());
      });

      test('applies a valid config override for the run', () async {
        final harness = _Harness()..serveReplies([_textReply('one')]);
        final started = await harness.startPrimary();

        await started.agent.run(
          transcriptOf([userEntry('hi')]),
          config: config(systemPrompt: 'Be loud.'),
        );
        await pumpEventQueue();

        final system = harness.requests.single.messages.first;
        expect((system as CompletionSystemMessage).text, 'Be loud.');
      });

      test('rejects an invalid config override', () async {
        final harness = _Harness();
        final started = await harness.startPrimary();

        final result = await started.agent.run(
          transcriptOf([]),
          config: config(reasoningMode: ''),
        );

        expect(
          result,
          _rejected<RunRejected>(AgentRuntimeRejectionReason.invalidConfig),
        );
      });

      test('rejects unknown agents', () async {
        final harness = _Harness();

        final result = await harness.runtime.run(
          subagentHandle,
          transcriptOf([]),
          null,
          TurnGoal.respond,
        );

        expect(
          result,
          _rejected<RunRejected>(AgentRuntimeRejectionReason.unknownAgent),
        );
      });

      test('rejects a run while a turn is live', () async {
        final harness = _Harness()
          ..serve([StreamController<CompletionEvent>().stream]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([]));

        final result = await started.agent.run(transcriptOf([]));

        expect(
          result,
          _rejected<RunRejected>(AgentRuntimeRejectionReason.busy),
        );
      });

      test('surfaces stream errors as loop failures', () async {
        final harness = _Harness()..serve([Stream.error(StateError('boom'))]);
        final started = await harness.startPrimary();

        await started.agent.run(transcriptOf([]));
        await pumpEventQueue();

        final failed = started.events.whereType<AgentFailed>().single;
        expect(failed.reason, AgentRunFailureReason.loopFailed);
        expect(failed.message, 'Bad state: boom');
      });
    });

    group('tool results', () {
      test('a refused step dispatches no completion', () async {
        final harness = _Harness()..serveReplies([_toolReply]);
        final started = await harness.startPrimary(
          agentConfig: config(tools: [tool('echo')]),
        );
        final context = _context();
        final answer = Completer<StepAdmission>();
        when(() => context.admit(any())).thenAnswer((_) => answer.future);
        await started.agent.run(
          transcriptOf([userEntry('go')]),
          context: context,
        );
        await pumpEventQueue();
        verifyNever(() => context.admit(any()));
        await started.agent.submitToolResults([
          started.reply,
        ], stepId: started.tools.entry.id);
        await pumpEventQueue();
        verify(() => context.admit(any())).called(1);
        expect(
          await started.agent.interrupt(),
          _rejected<InterruptionRejected>(AgentRuntimeRejectionReason.busy),
        );
        expect(started.eventTypes.last, AgentUpdated);
        expect(harness.requests, hasLength(1));
        answer.complete(const StepRefused('No longer authorized.'));
        await pumpEventQueue();
        expect(started.eventTypes.last, AgentFailed);
        expect(harness.requests, hasLength(1));
      });

      test('a cancelled admission cannot reach a new run', () async {
        final harness = _Harness()
          ..serveReplies([_toolReply, _textReply('done')]);
        final started = await harness.startPrimary(
          agentConfig: config(tools: [tool('echo')]),
        );
        final context = _context();
        final answer = Completer<StepAdmission>();
        when(() => context.admit(any())).thenAnswer((_) => answer.future);
        await started.agent.run(
          transcriptOf([userEntry('go')]),
          context: context,
        );
        await pumpEventQueue();
        await started.agent.submitToolResults([
          started.reply,
        ], stepId: started.tools.entry.id);
        await pumpEventQueue();
        await started.agent.cancel();
        await pumpEventQueue();
        expect(started.eventTypes.last, AgentCancelled);
        await started.agent.run(transcriptOf([userEntry('other')]));
        answer.complete(StepAdmitted([userEntry('late')]));
        await pumpEventQueue();
        expect(harness.requests, hasLength(2));
        final last = harness.requests.last.messages.last;
        expect((last as CompletionUserMessage).text, 'other');
        expect(started.eventTypes.last, AgentCompleted);
      });

      test('applies responses and continues the loop', () async {
        final harness = _Harness()
          ..serveReplies([_toolReply, _textReply('done')]);
        final started = await harness.startPrimary(
          agentConfig: config(tools: [tool('echo')]),
        );
        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();
        expect(started.events.last, isA<AgentToolsRequested>());

        final reply = started.reply;
        expect(
          await started.agent.submitToolResults([
            reply,
          ], stepId: TranscriptEntryId.v7()),
          isA<SubmitToolResultsRejected>(),
        );
        for (final group in [
          <ToolReply>[],
          [reply, reply],
          [_reply('wrong')],
        ]) {
          expect(
            await started.agent.submitToolResults(
              group,
              stepId: started.tools.entry.id,
            ),
            isA<SubmitToolResultsRejected>(),
          );
        }
        expect(started.events.whereType<AgentToolResponseApplied>(), isEmpty);
        final result = await started.agent.submitToolResults([
          reply,
        ], stepId: started.tools.entry.id);
        await pumpEventQueue();

        expect(result, const SubmitToolResultsAccepted());
        expect(started.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentTelemetryUpdated,
          AgentToolCallEmitted,
          AgentToolsRequested,
          AgentToolResponseApplied,
          AgentUpdated,
          AgentStepStarted,
          AgentTextDelta,
          AgentTelemetryUpdated,
          AgentCompleted,
        ]);
        final applied = started.events
            .whereType<AgentToolResponseApplied>()
            .single;
        final updated = started.events.whereType<AgentUpdated>().single;
        final toolEntry = updated.transcript.entries.last;
        expect(toolEntry.id, applied.entryId);
        expect(applied.entryId, reply.entryId);
        expect(applied.blockId, reply.blockId);
        expect(toolEntry.role, Role.tool);
        expect(toolEntry.name, 'echo');
        expect(toolEntry.blocks.single.id, applied.blockId);
        final followUp = harness.requests.last.messages.last;
        expect((followUp as CompletionToolResultMessage).content, 'ok');
        expect(harness.requests.last.tools.single.name, 'echo');
      });

      test('carries follow-up messages into the next request', () async {
        final harness = _Harness()
          ..serveReplies([_toolReply, _textReply('done')]);
        final started = await harness.startPrimary(
          agentConfig: config(tools: [tool('echo')]),
        );
        await started.agent.run(
          transcriptOf([userEntry('hi')]),
          context: _context([userEntry('also')]),
        );
        await pumpEventQueue();

        final result = await started.agent.submitToolResults([
          started.reply,
        ], stepId: started.tools.entry.id);
        await pumpEventQueue();

        expect(result, const SubmitToolResultsAccepted());
        expect(started.completed, isTrue);
        final updates = started.events.whereType<AgentUpdated>().toList();
        expect(updates, hasLength(2));
        expect(updates.last.transcript.entries.last.role, Role.user);
        final messages = harness.requests.last.messages;
        expect(
          messages[messages.length - 2],
          isA<CompletionToolResultMessage>(),
        );
        expect((messages.last as CompletionUserMessage).text, 'also');
      });

      test('rejects submissions when no turn is waiting', () async {
        final harness = _Harness()
          ..serve([StreamController<CompletionEvent>().stream]);
        final started = await harness.startPrimary();

        expect(
          await started.agent.submitToolResults(
            const [],
            stepId: TranscriptEntryId.v7(),
          ),
          _rejected<SubmitToolResultsRejected>(
            AgentRuntimeRejectionReason.agentNotRunning,
          ),
        );
        expect(
          await harness.runtime.submitToolResults(
            subagentHandle,
            const [],
            stepId: TranscriptEntryId.v7(),
          ),
          _rejected<SubmitToolResultsRejected>(
            AgentRuntimeRejectionReason.unknownAgent,
          ),
        );

        await started.agent.run(transcriptOf([]));

        expect(
          await started.agent.submitToolResults(
            const [],
            stepId: TranscriptEntryId.v7(),
          ),
          _rejected<SubmitToolResultsRejected>(
            AgentRuntimeRejectionReason.busy,
          ),
        );
      });
    });

    group('compaction', () {
      test('asks for a prompt, folds, and continues', () async {
        final harness = _Harness(contextWindow: 100)
          ..serveReplies([
            _textReply('first'),
            [
              const CompletionTextDelta(' folded'),
              const CompletionUsageReported(
                promptTokens: 30,
                completionTokens: 8,
              ),
              _finished,
            ],
            _textReply('second'),
          ]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();
        final completed = started.events.whereType<AgentCompleted>().single;
        started.events.clear();

        await started.agent.run(
          transcriptOf([...completed.transcript.entries, userEntry('more')]),
        );
        await pumpEventQueue();
        expect(started.eventTypes, [
          AgentStarted,
          AgentCompactionStarted,
          AgentNeedsCompactionPrompt,
        ]);

        final result = await started.agent.submitCompactionPrompt(
          compactionContent,
        );
        await pumpEventQueue();

        expect(result, const SubmitCompactionPromptAccepted());
        expect(started.eventTypes, [
          AgentStarted,
          AgentCompactionStarted,
          AgentNeedsCompactionPrompt,
          AgentSummaryDelta,
          AgentSummaryDelta,
          AgentCompactionCompleted,
          AgentUpdated,
          AgentCheckpointRequested,
        ]);

        final resumed = await started.acknowledge();
        await pumpEventQueue();

        expect(resumed, isTrue);
        expect(started.eventTypes.sublist(8), [
          AgentStepStarted,
          AgentTextDelta,
          AgentTelemetryUpdated,
          AgentCompleted,
        ]);
        expect(harness.requests, hasLength(3));
        expect(harness.requests[1].tools, isEmpty);
        expect(harness.snapshots.last.leases.single.residentTokens, 60);
      });

      test('rejects a prompt when no turn is waiting for one', () async {
        final harness = _Harness()
          ..serve([StreamController<CompletionEvent>().stream]);
        final started = await harness.startPrimary();

        expect(
          await started.agent.submitCompactionPrompt(compactionContent),
          _rejected<SubmitCompactionPromptRejected>(
            AgentRuntimeRejectionReason.agentNotRunning,
          ),
        );

        await started.agent.run(transcriptOf([]));

        expect(
          await started.agent.submitCompactionPrompt(compactionContent),
          _rejected<SubmitCompactionPromptRejected>(
            AgentRuntimeRejectionReason.busy,
          ),
        );
      });

      test('a compact goal folds once and completes without a step', () async {
        final harness = _Harness(contextWindow: 100)
          ..serveReplies([
            [
              const CompletionTextDelta(' folded'),
              const CompletionUsageReported(
                promptTokens: 30,
                completionTokens: 8,
              ),
              _finished,
            ],
          ]);
        final started = await harness.startPrimary();

        final result = await started.agent.run(
          transcriptOf([userEntry('hi'), assistantEntry(text: 'yo')]),
          goal: TurnGoal.compact,
        );
        await pumpEventQueue();

        expect(result, const RunAccepted());
        expect(started.eventTypes, [
          AgentStarted,
          AgentCompactionStarted,
          AgentNeedsCompactionPrompt,
        ]);

        await started.agent.submitCompactionPrompt(compactionContent);
        await pumpEventQueue();
        expect(
          await started.agent.acknowledgeCheckpoint(TranscriptEntryId.v7()),
          isFalse,
        );
        expect(await started.acknowledge(), isTrue);
        expect(await started.acknowledge(), isFalse);
        await pumpEventQueue();

        expect(started.eventTypes, [
          AgentStarted,
          AgentCompactionStarted,
          AgentNeedsCompactionPrompt,
          AgentSummaryDelta,
          AgentSummaryDelta,
          AgentCompactionCompleted,
          AgentUpdated,
          AgentCheckpointRequested,
          AgentCompleted,
        ]);
        expect(harness.requests, hasLength(1));
        expect(harness.requests.single.tools, isEmpty);
        expect(harness.snapshots.last.leases.single.residentTokens, 8);
        harness.serveReplies([_textReply('again')]);
        expect(
          await started.agent.run(transcriptOf([userEntry('again')])),
          const RunAccepted(),
        );
      });

      test('rejects a compact goal with nothing to fold', () async {
        final harness = _Harness();
        final started = await harness.startPrimary();

        expect(
          await started.agent.run(
            transcriptOf([summaryEntry('Earlier.')]),
            goal: TurnGoal.compact,
          ),
          _rejected<RunRejected>(AgentRuntimeRejectionReason.nothingToCompact),
        );
        expect(started.events, isEmpty);
      });

      test('cancels cleanly while waiting for a prompt', () async {
        final harness = _Harness(contextWindow: 100)
          ..serveReplies([_textReply('first')]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();
        final completed = started.events.whereType<AgentCompleted>().single;
        await started.agent.run(transcriptOf(completed.transcript.entries));
        await pumpEventQueue();

        expect(await started.agent.cancel(), const CancelAccepted());
        await pumpEventQueue();

        expect(started.events.last, isA<AgentCancelled>());
      });
    });

    group('interrupt', () {
      test('aborts the stream and pauses at a breakpoint', () async {
        final controller = StreamController<CompletionEvent>();
        final harness = _Harness()
          ..serve([controller.stream, Stream.fromIterable(_textReply('done'))]);
        final started = await harness.startPrimary();
        await started.agent.run(
          transcriptOf([userEntry('hi')]),
          context: _context([userEntry('now')]),
        );
        controller.add(const CompletionTextDelta('part'));
        await pumpEventQueue();

        final result = await started.agent.interrupt();
        controller.add(const CompletionTextDelta('late'));
        await controller.close();
        await pumpEventQueue();

        expect(result, const InterruptionAccepted());
        expect(harness.tokens.single.cancelled, completes);
        expect(started.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentTextDelta,
          AgentCheckpointRequested,
        ]);
        final paused = started.events.last as AgentCheckpointRequested;
        expect(
          (paused.entry!.blocks.single as TranscriptParagraphBlock).text,
          'part',
        );

        final resumed = await started.acknowledge();
        await pumpEventQueue();

        expect(resumed, isTrue);
        expect(started.completed, isTrue);
        final messages = harness.requests.last.messages;
        expect(
          messages[messages.length - 2],
          isA<CompletionAssistantMessage>(),
        );
        expect((messages.last as CompletionUserMessage).text, 'now');
      });

      test('changes nothing at a breakpoint', () async {
        final harness = _Harness()..serveReplies([_toolReply]);
        final started = await harness.startPrimary(
          agentConfig: config(tools: [tool('echo')]),
        );
        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();
        final eventCount = started.events.length;
        expect(started.events.last, isA<AgentToolsRequested>());

        expect(await started.agent.interrupt(), const InterruptionAccepted());
        await pumpEventQueue();

        expect(started.events, hasLength(eventCount));
      });

      test('is refused while a fold is in flight', () async {
        final summary = StreamController<CompletionEvent>();
        final harness = _Harness(contextWindow: 100)
          ..serve([Stream.fromIterable(_textReply('first')), summary.stream]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([userEntry('hi')]));
        await pumpEventQueue();
        final completed = started.events.whereType<AgentCompleted>().single;
        await started.agent.run(
          transcriptOf([...completed.transcript.entries, userEntry('more')]),
        );
        await pumpEventQueue();
        expect(started.events.last, isA<AgentNeedsCompactionPrompt>());

        expect(
          await started.agent.interrupt(),
          _rejected<InterruptionRejected>(
            AgentRuntimeRejectionReason.compacting,
          ),
        );

        await started.agent.submitCompactionPrompt(compactionContent);
        await pumpEventQueue();

        expect(
          await started.agent.interrupt(),
          _rejected<InterruptionRejected>(
            AgentRuntimeRejectionReason.compacting,
          ),
        );
        await summary.close();
      });

      test('rejects when nothing is running', () async {
        final harness = _Harness();
        final started = await harness.startPrimary();

        expect(
          await started.agent.interrupt(),
          _rejected<InterruptionRejected>(
            AgentRuntimeRejectionReason.agentNotRunning,
          ),
        );
        expect(
          await harness.runtime.interrupt(subagentHandle),
          _rejected<InterruptionRejected>(
            AgentRuntimeRejectionReason.unknownAgent,
          ),
        );

        await harness.runtime.dispose();

        expect(
          await started.agent.interrupt(),
          _rejected<InterruptionRejected>(
            AgentRuntimeRejectionReason.disposed,
          ),
        );
      });
    });

    group('cancel', () {
      test('aborts the stream and ignores late events', () async {
        final controller = StreamController<CompletionEvent>();
        final harness = _Harness()..serve([controller.stream]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([userEntry('hi')]));
        controller.add(const CompletionTextDelta('part'));
        await pumpEventQueue();

        final result = await started.agent.cancel();
        controller.add(const CompletionTextDelta('late'));
        await controller.close();
        await pumpEventQueue();

        expect(result, const CancelAccepted());
        expect(harness.tokens.single.cancelled, completes);
        expect(started.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentTextDelta,
          AgentCancelled,
        ]);
        final cancelled = started.events.last as AgentCancelled;
        expect(cancelled.transcript.entries, hasLength(2));
        harness.serveReplies([_textReply('again')]);
        expect(
          await started.agent.run(transcriptOf([])),
          const RunAccepted(),
          reason: 'the cancelled turn is torn down',
        );
      });

      test('rejects when nothing is running', () async {
        final harness = _Harness();
        final started = await harness.startPrimary();

        expect(
          await started.agent.cancel(),
          _rejected<CancelRejected>(
            AgentRuntimeRejectionReason.agentNotRunning,
          ),
        );
        expect(
          await harness.runtime.cancel(subagentHandle),
          _rejected<CancelRejected>(AgentRuntimeRejectionReason.unknownAgent),
        );
      });
    });

    group('disposeAgent', () {
      test('retains a non-runnable handle for an unreconciled open', () async {
        final harness = _Harness();
        when(() => harness.sessions.open(any())).thenAnswer(
          (_) async =>
              const AgentSessionFailed(message: 'lost open', uncertain: true),
        );
        when(() => harness.sessions.close(any())).thenAnswer(
          (_) async => const AgentCloseFailed(message: 'lost close'),
        );
        final start =
            await harness.runtime.startPrimary(config: config())
                as StartPrimaryRejected;
        expect(start.message, 'lost open');
        final held = start.pendingRelease!;
        expect(
          await held.run(transcriptOf([])),
          _rejected<RunRejected>(AgentRuntimeRejectionReason.busy),
        );
        expect(
          await harness.runtime.startSubagent(config: config()),
          isA<StartSubagentRejected>(),
        );
        when(
          () => harness.sessions.close(_primaryIdentity),
        ).thenAnswer((_) async => const AgentLeaseUnknown());
        expect(
          await harness.runtime.disposeAgent(held),
          isA<DisposeAgentDisposed>(),
        );
        verify(() => harness.sessions.close(_primaryIdentity)).called(2);
      });

      test(
        'keeps the allocation until a coalesced retry confirms release',
        () async {
          final harness = _Harness();
          final primary = await harness.startPrimary();
          final close = Completer<AgentCloseOutcome>();
          when(
            () => harness.sessions.close(_primaryIdentity),
          ).thenAnswer((_) => close.future);
          final first = harness.runtime.disposeAgent(primary.agent);
          final second = harness.runtime.disposeAgent(primary.agent);
          close.complete(const AgentClosePending());
          expect(
            await first,
            _rejected<DisposeAgentRejected>(AgentRuntimeRejectionReason.busy),
          );
          expect(await second, isA<DisposeAgentRejected>());
          verify(() => harness.sessions.close(_primaryIdentity)).called(1);
          expect(primary.events, isEmpty);
          expect(
            await harness.runtime.startPrimary(config: config()),
            isA<StartPrimaryRejected>(),
          );
          when(
            () => harness.sessions.close(_primaryIdentity),
          ).thenAnswer((_) async => const AgentCloseFailed(message: 'refused'));
          final refused =
              await harness.runtime.disposeAgent(primary.agent)
                  as DisposeAgentRejected;
          expect(refused.message, 'refused');
          when(
            () => harness.sessions.close(_primaryIdentity),
          ).thenAnswer((_) async => const AgentLeaseClosed());
          expect(
            await harness.runtime.disposeAgent(primary.agent),
            isA<DisposeAgentDisposed>(),
          );
          expect(primary.eventTypes, [AgentEnded]);
        },
      );

      test('ends the agent and updates the pool', () async {
        final harness = _Harness();
        final started = await harness.startPrimary();

        final result = await harness.runtime.disposeAgent(started.agent);
        await pumpEventQueue();

        expect(result, const DisposeAgentDisposed());
        expect(started.eventTypes, [AgentEnded]);
        expect(harness.snapshots.last.leases, isEmpty);
        verify(() => harness.sessions.close(_primaryIdentity)).called(1);
        expect(
          await harness.runtime.disposeAgent(started.agent),
          _rejected<DisposeAgentRejected>(
            AgentRuntimeRejectionReason.unknownAgent,
          ),
        );
      });

      test('emits one snapshot for the closed session', () async {
        final harness = _Harness(reservesSubagentClaims: true);
        await harness.startPrimary();
        final helper = await harness.startSubagent();
        await pumpEventQueue();
        final before = harness.snapshots.length;

        await harness.runtime.disposeAgent(helper.agent);
        await pumpEventQueue();

        expect(harness.snapshots, hasLength(before + 1));
        expect(harness.snapshots.last.leases, hasLength(1));
        expect(harness.snapshots.last.reservedClaims, 0);
      });

      test('rejects while a turn is live', () async {
        final harness = _Harness()
          ..serve([StreamController<CompletionEvent>().stream]);
        final started = await harness.startPrimary();
        await started.agent.run(transcriptOf([]));

        final result = await harness.runtime.disposeAgent(started.agent);

        expect(
          result,
          _rejected<DisposeAgentRejected>(AgentRuntimeRejectionReason.busy),
        );
      });
    });

    group('dispose', () {
      test('unexpected close errors retain ownership through retry', () async {
        final harness = _Harness();
        final primary = await harness.startPrimary();
        when(
          () => harness.sessions.close(_primaryIdentity),
        ).thenThrow(StateError('lost response'));
        expect(
          await harness.runtime.disposeAgent(primary.agent),
          isA<DisposeAgentRejected>(),
        );
        expect(
          await primary.agent.run(transcriptOf([userEntry('wait')])),
          isA<RunRejected>(),
        );
        when(
          () => harness.sessions.close(_primaryIdentity),
        ).thenAnswer((_) async => const AgentLeaseUnknown());
        when(harness.sessions.dispose).thenThrow(StateError('lost response'));
        expect(await harness.runtime.dispose(), isA<DisposeRuntimeFailed>());
        when(
          harness.sessions.dispose,
        ).thenAnswer((_) async => const AgentLeaseClosed());
        expect(await harness.runtime.dispose(), isA<DisposeRuntimeSucceeded>());
        verify(() => harness.sessions.close(_primaryIdentity)).called(2);
      });

      test(
        'retries only failed workers before releasing the primary',
        () async {
          final harness = _Harness();
          final primary = await harness.startPrimary();
          await harness.startSubagent();
          await harness.startSubagent();
          expect(
            await harness.runtime.disposeAgent(primary.agent),
            isA<DisposeAgentRejected>(),
          );
          when(() => harness.sessions.close(_helperIdentity)).thenAnswer(
            (_) async => const AgentCloseFailed(message: 'worker refused'),
          );
          final first = harness.runtime.dispose();
          expect(harness.runtime.dispose(), same(first));
          expect(
            (await first as DisposeRuntimeFailed).message,
            'worker refused',
          );
          verifyNever(() => harness.sessions.close(_primaryIdentity));
          verifyNever(harness.sessions.dispose);
          when(
            () => harness.sessions.close(_helperIdentity),
          ).thenAnswer((_) async => const AgentLeaseClosed());
          when(
            harness.sessions.dispose,
          ).thenAnswer((_) async => const AgentClosePending());
          expect(await harness.runtime.dispose(), isA<DisposeRuntimeFailed>());
          when(
            harness.sessions.dispose,
          ).thenAnswer((_) async => const AgentLeaseClosed());
          expect(
            await harness.runtime.dispose(),
            isA<DisposeRuntimeSucceeded>(),
          );
          verify(() => harness.sessions.close(_primaryIdentity)).called(1);
          verify(() => harness.sessions.close(_helperIdentity)).called(2);
          verify(
            () => harness.sessions.close(
              const AgentIdentity(
                id: 'subagent:3',
                kind: AgentIdentityKind.subagent,
              ),
            ),
          ).called(1);
        },
      );

      test('gives separate runtime instances distinct allocations', () async {
        CompletionAgentRuntime create() =>
            CompletionAgentRuntime.perAgentWindow(
              client: _MockCompletionClient(),
              options: const AgentRuntimeOptions(
                modelId: 'test/model',
                contextWindow: 1000,
                maxAgents: 2,
              ),
              planner: const SubmissionPlanner.unmeasured(),
            );
        final first = create();
        final next = create();
        final oldAgent =
            (await first.startPrimary(config: config()) as StartPrimaryStarted)
                .agent;
        await first.dispose();
        final newAgent =
            (await next.startPrimary(config: config()) as StartPrimaryStarted)
                .agent;
        expect(newAgent.handle.id, isNot(oldAgent.handle.id));
        expect(await next.disposeAgent(oldAgent), isA<DisposeAgentRejected>());
        expect(await next.disposeAgent(newAgent), isA<DisposeAgentDisposed>());
        await next.dispose();
      });

      test('cancels live turns, ends agents, and releases sessions', () async {
        final harness = _Harness()
          ..serve([StreamController<CompletionEvent>().stream]);
        final running = await harness.startPrimary();
        final idle = await harness.startSubagent();
        await running.agent.run(transcriptOf([userEntry('hi')]));

        final result = await harness.runtime.dispose();
        await pumpEventQueue();

        expect(result, const DisposeRuntimeSucceeded());
        expect(harness.tokens.single.cancelled, completes);
        expect(running.eventTypes, [
          AgentStarted,
          AgentStepStarted,
          AgentCancelled,
          AgentEnded,
        ]);
        expect(idle.eventTypes, [AgentEnded]);
        verify(() => harness.sessions.close(_primaryIdentity)).called(1);
        verify(() => harness.sessions.close(_helperIdentity)).called(1);
        verify(harness.sessions.dispose).called(1);
        expect(harness.reports.hasListener, isFalse);
        expect(
          await harness.runtime.dispose(),
          const DisposeRuntimeSucceeded(),
        );
      });
    });
  });
}
