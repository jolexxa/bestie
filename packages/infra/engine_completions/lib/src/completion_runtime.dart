import 'dart:async';
import 'dart:math' as math;

import 'package:engine_completions/src/agent_sequence_session.dart';
import 'package:engine_completions/src/completion_turn.dart';
import 'package:engine_completions/src/models/agent_lease_models.dart';
import 'package:engine_completions/src/models/completion_models.dart';
import 'package:engine_completions/src/stop_matcher.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_scheduler/engine_scheduler.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Runs chat completions for leased agents on one loaded model.
abstract interface class EngineCompletionRuntime {
  int get contextSize;

  int get maxAgents;

  /// Leases a sequence for the primary agent [agentId]. Opening an agent
  /// that already holds a lease answers with its existing lease.
  Future<AgentOpenOutcome> openPrimary(String agentId);

  /// Leases a sequence for the subagent [agentId], claiming an equal share
  /// of the context. Opening an agent that already holds a lease answers
  /// with its existing lease.
  Future<AgentOpenOutcome> openSubagent(String agentId);

  /// Gives [agentId]'s sequence back, cancelling its running completion.
  Future<AgentCloseOutcome> close(String agentId);

  /// Closes every agent's lease, subagents first.
  Future<AgentCloseOutcome> closeAll();

  /// Counts the formatted prompt without claiming space or starting a turn.
  Future<EnginePromptMeasurement> measure(EngineCompletionRequest request);

  Future<EngineCompletionStart> complete(EngineCompletionRequest request);

  /// The pool now, or for a runtime running elsewhere, as of the last
  /// change it reported.
  PoolSnapshot get pool;

  /// A snapshot whenever a lease opens or closes, a completion settles, or a
  /// step changes how many tokens an agent's sequence holds.
  Stream<PoolSnapshot> get poolChanges;

  /// Cancels every completion and releases every lease. The runtime refuses
  /// everything afterwards.
  Future<void> dispose();
}

/// A [EngineCompletionRuntime] that batches every running completion into one
/// scheduler step per pump, yielding to the event loop between pumps.
final class ScheduledEngineCompletionRuntime
    implements EngineCompletionRuntime {
  ScheduledEngineCompletionRuntime({
    required Allocator allocator,
    required SequenceScheduler scheduler,
    required Detokenizer tokenizer,
    required ModelProfile profile,
    required EngineSampling defaultSampling,
    PromptPreparer? preparer,
    this.systemNote,
    CallIdMinter? callIdMinter,
  }) : _allocator = allocator,
       _scheduler = scheduler,
       _tokenizer = tokenizer,
       _profile = profile,
       _preparer = preparer,
       _defaultSampling = defaultSampling,
       _callIdMinter = callIdMinter ?? CallIdMinter();

  /// Extra context for leased agents, included before measuring the prompt.
  final String Function(List<PromptTool> tools)? systemNote;
  final Allocator _allocator;
  final SequenceScheduler _scheduler;
  Detokenizer _tokenizer;
  final ModelProfile _profile;
  PromptPreparer? _preparer;
  final EngineSampling _defaultSampling;
  final CallIdMinter _callIdMinter;
  final _sessions = <String, AgentSequenceSession>{};
  final _turns = <EngineCompletionTurn>[];
  final _borrowed = <AgentSequenceSession>{};
  final _poolChanges = StreamController<PoolSnapshot>.broadcast();
  Map<String, PoolLease> _publishedUsage = const {};
  Future<void>? _driving;
  Future<void> _encodes = Future.value();
  EngineCompletionTurn? _encoding;
  var _disposed = false;
  Completer<void>? _drain;
  final _closing = <String>{};
  final _resumeFailures = <String, AgentCloseFailed>{};

  /// Stop admission synchronously. Already accepted work runs to the end of
  /// its completion, including any outstanding native encoder calls.
  Future<void> pause() async {
    final drain = _drain ??= Completer<void>();
    _checkDrained();
    await drain.future;
    await _encodes;
  }

  void _checkDrained() {
    final drain = _drain;
    if (drain != null && !drain.isCompleted && _turns.isEmpty) {
      drain.complete();
    }
  }

  void resume({
    required Detokenizer tokenizer,
    required PromptPreparer? preparer,
  }) {
    _tokenizer = tokenizer;
    _preparer = preparer;
    _drain = null;
    _releaseClosing(resuming: true);
    _publishPool();
  }

  @override
  int get contextSize => _allocator.contextSize;

  @override
  int get maxAgents => _allocator.maxSequences;

  /// Each subagent's equal share of the whole context.
  int get _claimSize => math.max(1, contextSize ~/ maxAgents);

  @override
  Stream<PoolSnapshot> get poolChanges => _poolChanges.stream;

  @override
  PoolSnapshot get pool => PoolSnapshot(
    contextSize: contextSize,
    maxAgents: maxAgents,
    agents: [
      for (final session in _sessions.values)
        session.poolLease(
          usedTokens: _allocator.account(session.lease).committed,
          pendingTokens: _allocator.account(session.lease).reserved,
        ),
    ],
    borrowedTokens: _borrowed.fold(
      0,
      (total, session) => total + session.claimedTokens,
    ),
  );

  @override
  Future<AgentOpenOutcome> openPrimary(String agentId) async =>
      _existing(agentId) ??
      switch (_allocator.reservePrimary(sampling: _defaultSampling)) {
        ReservePrimarySucceeded(:final lease) => _admit(agentId, lease),
        ReserveLeaseFailed(:final reason) => reason.toOpenOutcome(),
      };

  @override
  Future<AgentOpenOutcome> openSubagent(String agentId) async =>
      _existing(agentId) ??
      switch (_allocator.reserveSubagent(
        contextSize: _claimSize,
        sampling: _defaultSampling,
      )) {
        ReserveSubagentSucceeded(:final lease) => _admit(agentId, lease),
        ReserveLeaseFailed(:final reason) => reason.toOpenOutcome(),
      };

  /// The answer for an agent that needs no new lease, or null to lease one.
  AgentOpenOutcome? _existing(String agentId) {
    if (_disposed) {
      return const AgentLeaseFailed(message: 'The runtime is shut down.');
    }
    if (_drain != null) {
      return const AgentLeaseFailed(message: 'Inference paused.');
    }
    if (_closing.contains(agentId)) {
      return const AgentLeaseFailed(message: 'Lease release is unfinished.');
    }
    final existing = _sessions[agentId];
    return existing == null
        ? null
        : AgentLeaseOpened(claimedTokens: existing.claimedTokens);
  }

  AgentOpenOutcome _admit(String agentId, Lease lease) {
    final session = AgentSequenceSession(
      id: agentId,
      lease: lease,
      sampling: _defaultSampling,
    );
    _sessions[agentId] = session;
    _publishPool();
    return AgentLeaseOpened(claimedTokens: session.claimedTokens);
  }

  @override
  Future<AgentCloseOutcome> close(String agentId) async {
    final session = _sessions[agentId];
    if (session == null) return const AgentLeaseUnknown();
    _closing.add(agentId);
    if (_drain?.isCompleted ?? false) return const AgentClosePending();
    final outcome = _resumeFailures.remove(agentId) ?? _release(session);
    _checkDrained();
    _publishPool();
    return outcome;
  }

  @override
  Future<AgentCloseOutcome> closeAll() async {
    _closing.addAll(_sessions.keys);
    if (_drain?.isCompleted ?? false) {
      return _closing.isEmpty
          ? const AgentLeaseClosed()
          : const AgentClosePending();
    }
    final result = _releaseClosing(resuming: false);
    _checkDrained();
    for (final session in _borrowed.toList()) {
      if (session.turn == null) _settle(session);
    }
    _publishPool();
    return result;
  }

  AgentCloseOutcome _releaseClosing({required bool resuming}) {
    AgentCloseOutcome result = const AgentLeaseClosed();
    final closing = _sessions.values.where((s) => _closing.contains(s.id));
    for (final session in [
      ...closing.where((s) => s.isSubagent),
      ...closing.where((s) => !s.isSubagent),
    ]) {
      final outcome = _resumeFailures.remove(session.id) ?? _release(session);
      if (resuming && outcome is AgentCloseFailed) {
        _resumeFailures[session.id] = outcome;
      }
      result = result.combine(outcome);
    }
    return result;
  }

  AgentCloseOutcome _release(AgentSequenceSession session) {
    if (!session.isSubagent && _sessions.values.any((s) => s.isSubagent)) {
      return const AgentClosePending();
    }
    if (session.turn case final turn?) {
      _turns.remove(turn);
      turn.fail(
        EngineCompletionFailure.cancelled,
        'The agent lease was closed.',
      );
    }
    _settle(session);
    if (_scheduler.release(session.lease) case ReleaseLeaseFailed(
      :final reason,
    )) {
      return AgentCloseFailed(
        message: 'Could not release sequence: ${reason.name}.',
      );
    }
    _closing.remove(session.id);
    _sessions.remove(session.id);
    return const AgentLeaseClosed();
  }

  EngineCompletionRejected? _checkRequest(String? agentId) {
    if (_disposed) {
      return const EngineCompletionRejected(
        reason: EngineCompletionRejection.disposed,
        message: 'The runtime is shut down.',
      );
    }
    if (_drain != null) {
      return const EngineCompletionRejected(
        reason: EngineCompletionRejection.suspended,
        message: 'Inference paused.',
      );
    }
    if (agentId != null &&
        (!_sessions.containsKey(agentId) || _closing.contains(agentId))) {
      return EngineCompletionRejected(
        reason: EngineCompletionRejection.unknownAgent,
        message: 'No lease is open for agent $agentId.',
      );
    }
    return null;
  }

  static EngineCompletionRejected _unreadable(
    PromptPreparationFailed failure,
  ) => EngineCompletionRejected(
    reason: EngineCompletionRejection.promptUnreadable,
    message: failure.message,
    image: failure.image,
  );

  int _effectiveLimit(AgentSequenceSession? session) => session == null
      ? _claimSize
      : _allocator.effectiveLimitFor(session.lease);

  @override
  Future<EnginePromptMeasurement> measure(
    EngineCompletionRequest request,
  ) async {
    if (_checkRequest(request.agentId) case final rejection?) return rejection;
    switch (_prepare(request)) {
      case final PromptPreparationFailed failure:
        return _unreadable(failure);
      case PromptPrepared(:final prompt, :final resources):
        try {
          return EnginePromptMeasured(
            promptTokens: prompt.length,
            effectiveLimit: _effectiveLimit(_sessions[request.agentId]),
          );
        } finally {
          resources?.dispose();
        }
    }
  }

  @override
  Future<EngineCompletionStart> complete(
    EngineCompletionRequest request,
  ) async {
    final agentId = request.agentId;
    if (_checkRequest(agentId) case final rejection?) return rejection;
    final session = _sessions[agentId];
    // A client can cancel and resubmit between scheduler steps.
    if (session?.turn?.phase == EngineCompletionTurnPhase.settled) {
      _sweepSettled();
    }
    if (session?.turn != null) {
      return EngineCompletionRejected(
        reason: EngineCompletionRejection.agentBusy,
        message: 'Agent $agentId is already running a completion.',
      );
    }

    switch (_prepare(request)) {
      case final PromptPreparationFailed failure:
        return _unreadable(failure);
      case final PromptPrepared input:
        var transferred = false;
        try {
          final result = _admitPrompt(request, session, input);
          transferred = result is EngineCompletionStarted;
          return result;
        } finally {
          if (!transferred) input.resources?.dispose();
        }
    }
  }

  List<PromptMessage> _messages(EngineCompletionRequest request) {
    final source = request.messages;
    final note = systemNote;
    if (note == null || request.agentId == null) return source;
    final extra = note(request.tools);
    return switch (source.firstOrNull) {
      PromptSystemMessage(:final content) => [
        PromptSystemMessage('$content\n\n$extra'),
        ...source.skip(1),
      ],
      _ => [PromptSystemMessage(extra), ...source],
    };
  }

  PreparePromptResult _prepare(EngineCompletionRequest request) {
    final messages = _messages(request);
    final formatter = _profile.formatter;
    if (messages.whereType<PromptContentMessage>().any(
      (m) => m.hasImages,
    )) {
      final preparer = _preparer;
      if (formatter is! ImagePromptFormatter || preparer == null) {
        return const PromptPreparationFailed(
          'Images require a compatible prompt profile and a loaded projector.',
        );
      }
      final parts = formatter.formatParts(
        messages: messages,
        tools: request.tools,
        reasoningMode: request.reasoningMode,
      );
      final result = preparer.prepare(parts, addBos: formatter.addBos);
      if (result case PromptPreparationFailed(image: final failed?)) {
        // The formatter can group answers in call order.
        final formatted = parts.whereType<PromptImage>().toList();
        final submitted = request.messages
            .whereType<PromptContentMessage>()
            .expand((m) => m.parts)
            .whereType<PromptImage>()
            .toList();
        final image = formatted[failed.index];
        var skip = formatted
            .take(failed.index)
            .where((p) => identical(p, image))
            .length;
        final index = submitted.indexWhere(
          (p) => identical(p, image) && skip-- == 0,
        );
        return PromptPreparationFailed(
          result.message,
          image: ImageRejection(index, failed.kind),
        );
      }
      return result;
    }
    final tokenized = _tokenizer.tokenize(
      TokenizeRequest(
        text: formatter.format(
          messages: messages,
          tools: request.tools,
          reasoningMode: request.reasoningMode,
        ),
        addSpecial: formatter.addBos,
      ),
    );
    return switch (tokenized) {
      TokenizeSucceeded(:final tokens) => PromptPrepared(
        PreparedPrompt(tokens, const []),
      ),
      TokenizeFailed(:final message) => PromptPreparationFailed(message),
    };
  }

  EngineCompletionStart _admitPrompt(
    EngineCompletionRequest request,
    AgentSequenceSession? session,
    PromptPrepared input,
  ) {
    final formatter = _profile.formatter;
    final prompt = input.prompt;
    final limit = _effectiveLimit(session);
    final ratio = request.compactionRatio;
    final threshold = ratio == null ? limit : (limit * ratio).floor();
    if (prompt.length >= threshold) {
      return EngineCompletionRejected(
        reason: EngineCompletionRejection.promptTooLarge,
        promptTokens: prompt.length,
        effectiveLimit: limit,
        message:
            'The prompt needs ${prompt.length} tokens before generation. '
            'The current limit is $limit tokens.',
      );
    }

    final runner = session ?? _borrow(request.sampling);
    if (runner == null) {
      return const EngineCompletionRejected(
        reason: EngineCompletionRejection.noCapacity,
        message: 'No sequence is free to lend.',
      );
    }
    if (!_allocator.reservePrompt(runner.lease, prompt.length)) {
      _settle(runner);
      return const EngineCompletionRejected(
        reason: EngineCompletionRejection.noCapacity,
        message: 'The lease cannot admit this prompt.',
      );
    }
    if (_applySampling(runner, request.sampling)
        case final SequenceSetSamplingFailed failed) {
      _settle(runner);
      return EngineCompletionRejected(
        reason: EngineCompletionRejection.engineFailed,
        message: 'The sampler could not be rebuilt: ${failed.reason.name}.',
      );
    }

    final turn = EngineCompletionTurn(
      session: runner,
      resources: input.resources,
      wake: _wake,
      prompt: prompt,
      parser: _profile.streamParser.start(
        knownToolNames: {for (final tool in request.tools) tool.name},
        reasoningPrefilled: formatter.prefillsReasoning(request.reasoningMode),
      ),
      detokenizer: _tokenizer,
      callIdMinter: _callIdMinter,
      stops: StopMatcher([
        ...request.stopSequences,
        ...formatter.stopSequences,
      ]),
      maxTokens: request.maxTokens,
    );
    runner.turn = turn;
    _turns.add(turn);
    _wake();
    return EngineCompletionStarted(turn.events);
  }

  AgentSequenceSession? _borrow(EngineSampling sampling) {
    final reserved = _allocator.reserveSubagent(
      contextSize: _claimSize,
      sampling: sampling,
    );
    if (reserved is! ReserveSubagentSucceeded) return null;
    final session = AgentSequenceSession(
      id: 'borrowed:${reserved.lease.sequence.id}',
      lease: reserved.lease,
      sampling: sampling,
    );
    _borrowed.add(session);
    _publishPool();
    return session;
  }

  /// Rebuilds [session]'s sampler for [sampling] when it differs from the
  /// last turn's, recording it only once the backend took it.
  SequenceSetSamplingResult _applySampling(
    AgentSequenceSession session,
    EngineSampling sampling,
  ) {
    if (session.sampling == sampling) {
      return const SequenceSetSamplingSucceeded();
    }
    final result = _scheduler.setSampling(session.lease, sampling);
    if (result is SequenceSetSamplingSucceeded) session.sampling = sampling;
    return result;
  }

  void _wake() {
    if (_turns.isNotEmpty) _driving ??= _drive();
  }

  Future<void> _drive() async {
    while (_turns.any(
      (turn) => turn.phase != EngineCompletionTurnPhase.encoding,
    )) {
      _pump();
      // A timer, not a microtask, so request handlers and client disconnects
      // get the event loop between steps.
      await Future<void>.delayed(Duration.zero);
    }
    _driving = null;
  }

  void _pump() {
    try {
      _step();
    } on Object catch (error) {
      for (final turn in _turns) {
        turn.fail(EngineCompletionFailure.engineFailed, '$error');
      }
    }
    _sweepSettled();
    _publishUsageChanges();
  }

  void _step() {
    _sweepSettled();
    if (_turns.isEmpty) return;
    final materializing = _turns.inPhase(
      EngineCompletionTurnPhase.materializing,
    );
    final decoding = _turns.inPhase(EngineCompletionTurnPhase.decoding);
    final results = _scheduler.stepBatch(
      samples: [for (final turn in decoding) turn.sampleRequest],
      materializes: [for (final turn in materializing) turn.materializeRequest],
    );
    for (final turn in materializing) {
      final result =
          results.materializes[turn.session.lease] ?? _missingMaterialize;
      turn.acceptMaterialize(result);
      if (result is SequenceEncodingRequired) {
        _encodes = _encodes.then((_) => _encode(turn, result));
      }
    }
    for (final turn in decoding) {
      turn.acceptSample(results.samples[turn.session.lease] ?? _missingSample);
    }
  }

  /// One projector owns the compute buffers. A cancelled lease can be
  /// released immediately, but its borrowed input must survive the encode.
  Future<void> _encode(
    EngineCompletionTurn turn,
    SequenceEncodingRequired request,
  ) async {
    if (turn.phase != EngineCompletionTurnPhase.encoding) return;
    _encoding = turn;
    turn.reportImageStage(ImageStage.encoding);
    try {
      turn.acceptEncoding(await request.input.encode(request.span));
    } on Object catch (error) {
      turn.acceptEncoding(EncodingFailed('Image encoding failed: $error'));
    } finally {
      _encoding = null;
      if (!identical(turn.session.turn, turn)) {
        request.input.dispose();
      } else if (turn.phase == EngineCompletionTurnPhase.settled) {
        _sweepSettled();
      } else {
        _wake();
      }
    }
  }

  void _sweepSettled() {
    final settled = _turns.inPhase(EngineCompletionTurnPhase.settled);
    if (settled.isEmpty) return;
    for (final turn in settled) {
      _turns.remove(turn);
      _settle(turn.session);
    }
    _checkDrained();
    _publishPool();
  }

  void _settle(AgentSequenceSession session) {
    if (!identical(_encoding, session.turn)) session.turn?.resources?.dispose();
    session.turn = null;
    if (_allocator.owns(session.lease)) {
      _allocator.account(session.lease).settle();
    }
    if (_borrowed.contains(session) &&
        _scheduler.release(session.lease) is ReleaseLeaseSucceeded) {
      _borrowed.remove(session);
    }
  }

  void _publishPool() {
    if (_poolChanges.isClosed) return;
    final snapshot = pool;
    _publishedUsage = {for (final agent in snapshot.agents) agent.id: agent};
    _poolChanges.add(snapshot);
  }

  void _publishUsageChanges() {
    for (final session in _sessions.values) {
      final previous = _publishedUsage[session.id];
      final account = _allocator.account(session.lease);
      if (previous?.usedTokens != account.committed ||
          previous?.pendingTokens != account.reserved) {
        _publishPool();
        return;
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await closeAll();
    for (final session in _borrowed) {
      session.turn?.fail(
        EngineCompletionFailure.cancelled,
        'The runtime shut down.',
      );
    }
    _wake();
    await _driving;
    await _encodes;
    await _poolChanges.close();
  }
}

const _missingMaterialize = SequenceMaterializeFailed(
  reason: SequenceSchedulerFailureReason.missingBatchResult,
);

const _missingSample = SequenceSampleFailed(
  reason: SequenceSchedulerFailureReason.missingBatchResult,
);

extension on List<EngineCompletionTurn> {
  List<EngineCompletionTurn> inPhase(EngineCompletionTurnPhase phase) => [
    for (final turn in this)
      if (turn.phase == phase) turn,
  ];
}

extension on ReserveLeaseFailureReason {
  AgentOpenOutcome toOpenOutcome() => switch (this) {
    ReserveLeaseFailureReason.primaryAlreadyReserved ||
    ReserveLeaseFailureReason.noSequenceCapacity =>
      const AgentLeaseNoCapacity(),
    ReserveLeaseFailureReason.invalidClaimSize ||
    ReserveLeaseFailureReason.insufficientClaimSpace =>
      const AgentLeaseInsufficientClaim(),
    ReserveLeaseFailureReason.schedulerFailure => AgentLeaseFailed(
      message: name,
    ),
  };
}
