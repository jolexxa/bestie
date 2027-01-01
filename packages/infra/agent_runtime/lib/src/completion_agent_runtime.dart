import 'dart:async';

import 'package:agent_runtime/src/agent_runtime_options.dart';
import 'package:agent_runtime/src/completion_agent.dart';
import 'package:agent_runtime/src/mapping/agent_identity_mapper.dart';
import 'package:agent_runtime/src/pool/pool_snapshot.dart';
import 'package:agent_runtime/src/submission/submission_planner.dart';
import 'package:agent_runtime/src/turn/agent_turn_data.dart';
import 'package:agent_runtime/src/turn/agent_turn_input.dart';
import 'package:agent_runtime/src/turn/agent_turn_logic.dart';
import 'package:agent_runtime/src/turn/agent_turn_output.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:clock/clock.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:logic_blocks/logic_blocks.dart';

/// Hosts agents whose steps are chat completions against an
/// [CompletionClient], holding a session per agent through [AgentSessions].
final class CompletionAgentRuntime implements AgentRuntime, AgentRuntimeHost {
  CompletionAgentRuntime({
    required this.client,
    required AgentSessions sessions,
    required this.options,
    required this.planner,
    this.allocateHandle = AgentHandle.allocate,
  }) : _sessions = sessions {
    _reports = sessions.pool.listen(_onReport);
  }

  /// A runtime for an endpoint that gives every agent a context window of
  /// its own.
  factory CompletionAgentRuntime.perAgentWindow({
    required CompletionClient client,
    required AgentRuntimeOptions options,
    required SubmissionPlanner planner,
  }) => CompletionAgentRuntime(
    client: client,
    sessions: PerAgentWindowSessions(contextWindow: options.contextWindow),
    options: options,
    planner: planner,
  );

  /// Streams the completions every agent step runs.
  final CompletionClient client;

  final SubmissionPlanner planner;

  /// How the runtime drives its model.
  final AgentRuntimeOptions options;

  final AgentSessions _sessions;
  final Map<AgentHandle, _AgentRecord> _records = {};
  final _pool = StreamController<ContextPoolSnapshot>.broadcast();
  final _spend = StreamController<double>.broadcast();
  late final StreamSubscription<AgentPoolReport> _reports;
  AgentPoolReport? _report;
  ContextPoolSnapshot? _lastSnapshot;
  final AgentHandle Function(AgentKind kind, String? label) allocateHandle;
  final _opening = <AgentHandle, Completer<void>>{};
  Future<DisposeRuntimeResult>? _disposal;
  var _disposed = false;

  int get contextWindow => options.contextWindow;

  @override
  int get maxAgents => options.maxAgents;

  @override
  bool get supportsImages => options.supportsImages;

  @override
  Stream<ContextPoolSnapshot> get pool => _pool.stream;

  @override
  Stream<double> get spend => _spend.stream;

  AgentHandle? get _primary => _records.keys
      .where((handle) => handle.kind == AgentKind.primary)
      .firstOrNull;

  @override
  Future<StartPrimaryResult> startPrimary({
    required AgentConfig config,
  }) async => switch (await _start(AgentKind.primary, config, null)) {
    _StartAdmitted(:final agent) => StartPrimaryStarted(agent),
    _StartRefused(:final reason, :final pendingRelease, :final message) =>
      StartPrimaryRejected(
        reason: reason,
        pendingRelease: pendingRelease,
        message: message,
      ),
  };

  @override
  Future<StartSubagentResult> startSubagent({
    required AgentConfig config,
    String? label,
  }) async => switch (await _start(AgentKind.subagent, config, label)) {
    _StartAdmitted(:final agent) => StartSubagentStarted(agent),
    _StartRefused(:final reason, :final pendingRelease, :final message) =>
      StartSubagentRejected(
        reason: reason,
        pendingRelease: pendingRelease,
        message: message,
      ),
  };

  Future<_StartOutcome> _start(
    AgentKind kind,
    AgentConfig config,
    String? label,
  ) async {
    final rejection = _startRejection(config, kind);
    if (rejection != null) return _StartRefused(rejection);
    final handle = allocateHandle(kind, label);
    final opening = _opening[handle] = Completer<void>();
    try {
      final result = await _sessions.open(toAgentIdentity(handle));
      switch (result) {
        case AgentSessionOpened():
          final agent = _register(handle, config);
          return _disposed
              ? const _StartRefused(AgentRuntimeRejectionReason.disposed)
              : _StartAdmitted(agent);
        case AgentSessionNoCapacity():
          return const _StartRefused(
            AgentRuntimeRejectionReason.noSequenceCapacity,
          );
        case AgentSessionInsufficientClaim():
          return const _StartRefused(
            AgentRuntimeRejectionReason.insufficientClaimSpace,
          );
        case AgentSessionFailed(:final message, :final uncertain):
          CompletionAgent? pending;
          if (uncertain) {
            final agent = _register(handle, config);
            final release = await _retire(_records[handle]!);
            if (!release.confirmed) pending = agent;
          }
          return _StartRefused(
            AgentRuntimeRejectionReason.schedulerFailure,
            message: message,
            pendingRelease: pending,
          );
      }
    } finally {
      _opening.remove(handle);
      opening.complete();
    }
  }

  AgentRuntimeRejectionReason? _startRejection(
    AgentConfig config,
    AgentKind kind,
  ) {
    if (_disposed) return AgentRuntimeRejectionReason.disposed;
    if (!config.isValid) return AgentRuntimeRejectionReason.invalidConfig;
    final primary = _primary;
    if (kind == AgentKind.primary &&
        (primary != null ||
            _opening.keys.any((h) => h.kind == AgentKind.primary))) {
      return AgentRuntimeRejectionReason.primaryAgentAlreadyCreated;
    }
    if (kind == AgentKind.subagent &&
        (primary == null || _records[primary]!.retiring)) {
      return AgentRuntimeRejectionReason.primaryAgentRequired;
    }
    if (_records.length + _opening.length >= maxAgents) {
      return AgentRuntimeRejectionReason.agentCapacityReached;
    }
    return null;
  }

  CompletionAgent _register(AgentHandle handle, AgentConfig config) {
    final record = _AgentRecord(handle: handle, config: config);
    _records[handle] = record;
    _emitPool();
    return CompletionAgent(
      handle: handle,
      events: record.events.stream,
      host: this,
    );
  }

  @override
  Future<DisposeAgentResult> disposeAgent(Agent agent) async {
    if (_disposed) {
      return const DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.disposed,
      );
    }
    final record = _records[agent.handle];
    if (record == null) {
      return const DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.unknownAgent,
      );
    }
    if (record.isRunning ||
        (record.handle.kind == AgentKind.primary &&
            (_opening.isNotEmpty || _records.length > 1))) {
      return const DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.busy,
      );
    }
    return switch (await _retire(record)) {
      AgentLeaseClosed() || AgentLeaseUnknown() => const DisposeAgentDisposed(),
      AgentClosePending() => const DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.busy,
        message: 'Lease release pending.',
      ),
      AgentCloseFailed(:final message) => DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.schedulerFailure,
        message: message,
      ),
    };
  }

  Future<AgentCloseOutcome> _retire(_AgentRecord record) {
    final active = record.closing;
    if (active != null && !active.isCompleted) return active.future;
    final attempt = record.closing = Completer<AgentCloseOutcome>();
    unawaited(_release(record, attempt));
    return attempt.future;
  }

  Future<void> _release(
    _AgentRecord record,
    Completer<AgentCloseOutcome> attempt,
  ) async {
    final AgentCloseOutcome result;
    try {
      result = await _sessions.close(toAgentIdentity(record.handle));
    } on Object {
      attempt.complete(
        const AgentCloseFailed(message: 'Agent release unconfirmed.'),
      );
      return;
    }
    if (result.confirmed) {
      await _closeRecord(record);
      _records.remove(record.handle);
    }
    attempt.complete(result);
  }

  @override
  Future<DisposeRuntimeResult> dispose() => _disposal ??= _dispose();

  Future<DisposeRuntimeResult> _dispose() async {
    _disposed = true;
    for (final record in _records.values) {
      if (record.isRunning) _cancelTurn(record);
    }
    await Future.wait(_opening.values.map((pending) => pending.future));
    AgentCloseOutcome result = const AgentLeaseClosed();
    for (final kind in [AgentKind.subagent, AgentKind.primary]) {
      final records = _records.values
          .where((r) => r.handle.kind == kind)
          .toList();
      for (final record in records) {
        result = result.combine(await _retire(record));
      }
      if (!result.confirmed) break;
    }
    if (result.confirmed) {
      try {
        result = await _sessions.dispose();
      } on Object {
        result = const AgentCloseFailed(
          message: 'Runtime release unconfirmed.',
        );
      }
    }
    if (!result.confirmed) {
      _disposal = null;
      return DisposeRuntimeFailed(
        message: result is AgentCloseFailed
            ? result.message
            : 'Lease release pending.',
      );
    }
    await _reports.cancel();
    await _pool.close();
    await _spend.close();
    return const DisposeRuntimeSucceeded();
  }

  @override
  Future<RunResult> run(
    AgentHandle handle,
    Transcript transcript,
    AgentConfig? config,
    TurnGoal goal, {
    SnapshotReader? snapshots,
    SubmissionContext? context,
  }) async {
    if (_disposed) {
      return const RunRejected(reason: AgentRuntimeRejectionReason.disposed);
    }
    final record = _records[handle];
    if (record == null) {
      return const RunRejected(
        reason: AgentRuntimeRejectionReason.unknownAgent,
      );
    }
    if (record.retiring || record.isRunning) {
      return const RunRejected(reason: AgentRuntimeRejectionReason.busy);
    }
    if (config != null) {
      if (!config.isValid) {
        return const RunRejected(
          reason: AgentRuntimeRejectionReason.invalidConfig,
        );
      }
      record.config = config;
    }
    if (goal == TurnGoal.compact && !transcript.hasFoldableEntries) {
      return const RunRejected(
        reason: AgentRuntimeRejectionReason.nothingToCompact,
      );
    }
    _startTurn(record, transcript, goal, snapshots, context);
    return const RunAccepted();
  }

  @override
  Future<bool> acknowledgeCheckpoint(
    AgentHandle handle,
    TranscriptEntryId stepId,
  ) async {
    if (_submitRejection<AwaitingCheckpointState>(handle) != null) return false;
    final logic = _records[handle]!.turn!.logic;
    if (logic.value.data.checkpointId != stepId) return false;
    logic.input(const CheckpointAcknowledged());
    return true;
  }

  @override
  Future<SubmitToolResultsResult> submitToolResults(
    AgentHandle handle,
    List<ToolReply> replies, {
    required TranscriptEntryId stepId,
  }) async {
    final rejection = _submitRejection<AwaitingToolsState>(handle);
    if (rejection != null) {
      return SubmitToolResultsRejected(reason: rejection);
    }
    final record = _records[handle]!;
    final step = record.turn!.logic.value.data.transcript.entries.last;
    final pending = step.toolCallBlocks;
    if (step.id != stepId ||
        !_paired(pending.map((block) => block.toolCall), replies)) {
      return const SubmitToolResultsRejected(
        reason: AgentRuntimeRejectionReason.invalidConfig,
      );
    }
    final entries = <TranscriptEntry>[];
    for (final ToolReply(:entryId, :blockId, :response) in replies) {
      record.events.add(
        AgentToolResponseApplied(
          timestamp: clock.now(),
          agent: handle,
          entryId: entryId,
          blockId: blockId,
          response: response,
        ),
      );
      entries.add(
        TranscriptEntry(
          id: entryId,
          role: Role.tool,
          name: response.toolName,
          blocks: [
            TranscriptToolCallResponseBlock(id: blockId, response: response),
          ],
        ),
      );
    }
    record.turn!.logic.input(
      ToolResultsSubmitted(entries: entries),
    );
    return const SubmitToolResultsAccepted();
  }

  static bool _paired(Iterable<ToolCall> calls, List<ToolReply> replies) {
    final remaining = calls.iterator;
    for (final reply in replies) {
      if (!remaining.moveNext()) return false;
      final call = remaining.current;
      if (call.id != reply.response.callId ||
          call.name != reply.response.toolName) {
        return false;
      }
    }
    return !remaining.moveNext();
  }

  @override
  Future<InterruptionResult> interrupt(AgentHandle handle) async {
    if (_disposed) {
      return const InterruptionRejected(
        reason: AgentRuntimeRejectionReason.disposed,
      );
    }
    final record = _records[handle];
    if (record == null) {
      return const InterruptionRejected(
        reason: AgentRuntimeRejectionReason.unknownAgent,
      );
    }
    if (!record.isRunning) {
      return const InterruptionRejected(
        reason: AgentRuntimeRejectionReason.agentNotRunning,
      );
    }
    final turn = record.turn!;
    final state = turn.logic.value;
    if (state is AwaitingCompactionPromptState || state is SummarizingState) {
      return const InterruptionRejected(
        reason: AgentRuntimeRejectionReason.compacting,
      );
    }
    if (state is AdmittingStepState) {
      return const InterruptionRejected(
        reason: AgentRuntimeRejectionReason.busy,
      );
    }
    if (state is StreamingState || state is PreparingSubmissionState) {
      turn
        ..abortWork()
        ..logic.input(const InterruptRequested());
    }
    return const InterruptionAccepted();
  }

  @override
  Future<SubmitCompactionPromptResult> submitCompactionPrompt(
    AgentHandle handle,
    CompactionPromptContent content,
  ) async {
    final rejection = _submitRejection<AwaitingCompactionPromptState>(handle);
    if (rejection != null) {
      return SubmitCompactionPromptRejected(reason: rejection);
    }
    _records[handle]!.turn!.logic.input(
      CompactionPromptSubmitted(content: content),
    );
    return const SubmitCompactionPromptAccepted();
  }

  @override
  Future<CancelResult> cancel(AgentHandle handle) async {
    if (_disposed) {
      return const CancelRejected(reason: AgentRuntimeRejectionReason.disposed);
    }
    final record = _records[handle];
    if (record == null) {
      return const CancelRejected(
        reason: AgentRuntimeRejectionReason.unknownAgent,
      );
    }
    if (!record.isRunning) {
      return const CancelRejected(
        reason: AgentRuntimeRejectionReason.agentNotRunning,
      );
    }
    _cancelTurn(record);
    return const CancelAccepted();
  }

  AgentRuntimeRejectionReason?
  _submitRejection<TExpected extends AgentTurnState>(
    AgentHandle handle,
  ) {
    if (_disposed) return AgentRuntimeRejectionReason.disposed;
    final record = _records[handle];
    if (record == null) return AgentRuntimeRejectionReason.unknownAgent;
    if (!record.isRunning) return AgentRuntimeRejectionReason.agentNotRunning;
    if (record.turn!.logic.value is! TExpected) {
      return AgentRuntimeRejectionReason.busy;
    }
    return null;
  }

  void _startTurn(
    _AgentRecord record,
    Transcript transcript,
    TurnGoal goal,
    SnapshotReader? snapshots,
    SubmissionContext? context,
  ) {
    final logic = AgentTurnLogic(
      data: AgentTurnData(
        handle: record.handle,
        config: record.config,
        goal: goal,
        transcript: transcript,
        modelId: options.modelId,
        contextWindow: options.contextWindow,
        exactAdmission: options.exactAdmission,
        supportsImages: supportsImages && snapshots != null,
        maxOutputTokens: options.maxOutputTokens,
        summaryMaxOutputTokens: options.summaryMaxOutputTokens,
        usage: record.usage,
      ),
    );
    final turn = _Turn(logic: logic, binding: logic.bind());
    record.turn = turn;
    TranscriptEntryId? plannedStep;
    turn.binding
      ..onOutput<AgentRuntimeEvent>(record.events.add)
      ..onOutput<AdmitStep>(
        (work) => turn.prepare((_) async {
          final admission = await context?.admit(work.stepId);
          return StepAdmissionResolved(
            work.stepId,
            admission ?? StepAdmitted(const []),
          );
        }),
      )
      ..onOutput<ResolveImages>(
        (work) => turn.prepare((token) async {
          final images = await work.plan.resolve(snapshots!, token);
          return ImagesResolved(images);
        }),
      )
      ..onOutput<PlanSubmission>(
        (work) => turn.prepare((token) async {
          // Image recovery rebuilds the same step with required content only.
          final retry = plannedStep == work.stepId;
          plannedStep = work.stepId;
          final window = logic.value.data.transcript.activeWindow;
          final entries = retry || context == null
              ? const <TranscriptEntry>[]
              : context.pending(
                  window.map((e) => e.id),
                );
          final required = context?.requirements(window);
          final result = await planner.plan(
            work.request,
            contextWindow: contextWindow,
            cancellationToken: token,
            optionalEntries: entries,
            requirements: required,
            permit: turn.permit(context, required, entries),
          );
          return SubmissionPlanned(result);
        }),
      )
      ..onOutput<SubmissionAccepted>((work) => turn.acknowledge(work, context!))
      ..onOutput<CompletionRequested>(
        (work) => _startStream(turn, work, context),
      )
      ..onOutput<UsageChanged>((work) {
        record.usage = work.usage;
        _emitPool();
      })
      ..onOutput<SpendReported>((work) => _spend.add(work.cost))
      ..onState<TerminalState>((_) => _scheduleTeardown(record, turn));
    logic
      ..start()
      ..input(const StepRequested());
  }

  void _startStream(
    _Turn turn,
    CompletionRequested work,
    SubmissionContext? context,
  ) {
    final token = turn.beginWork();
    final required = turn.logic.value.data.step == null
        ? null
        : context?.requirements(turn.logic.value.data.transcript.activeWindow);
    turn.subscription = client
        .complete(
          work.request.withRequirements(required),
          cancellationToken: token,
          permit: turn.permit(context, required, work.entries),
        )
        .listen(
          (event) => turn.logic.input(
            CompletionEventReceived(
              completionId: work.completionId,
              event: event,
            ),
          ),
          onError: (Object error) => turn.logic.input(
            CompletionStreamErrored(
              completionId: work.completionId,
              error: error,
            ),
          ),
          onDone: () => turn.logic.input(
            CompletionStreamEnded(completionId: work.completionId),
          ),
        );
  }

  void _cancelTurn(_AgentRecord record) {
    record.turn!
      ..abortWork()
      ..logic.input(const CancelRequested());
  }

  /// Stopping inside a transition would leave the logic block running.
  void _scheduleTeardown(_AgentRecord record, _Turn turn) {
    scheduleMicrotask(() {
      turn.dispose();
      if (identical(record.turn, turn)) record.turn = null;
    });
  }

  Future<void> _closeRecord(_AgentRecord record) async {
    record.turn?.dispose();
    record.turn = null;
    record.events.add(AgentEnded(timestamp: clock.now(), agent: record.handle));
    await record.events.close();
  }

  void _onReport(AgentPoolReport report) {
    _report = report;
    _emitPool();
  }

  void _emitPool() {
    final report = _report;
    if (report == null) return;
    final snapshot = poolSnapshotOf(
      report: report,
      usageByAgent: {
        for (final record in _records.values) record.handle: record.usage,
      },
    );
    if (snapshot == _lastSnapshot) return;
    _lastSnapshot = snapshot;
    _pool.add(snapshot);
  }
}

sealed class _StartOutcome {
  const _StartOutcome();
}

final class _StartAdmitted extends _StartOutcome {
  const _StartAdmitted(this.agent);

  final CompletionAgent agent;
}

final class _StartRefused extends _StartOutcome {
  const _StartRefused(this.reason, {this.pendingRelease, this.message});

  final Agent? pendingRelease;
  final String? message;

  final AgentRuntimeRejectionReason reason;
}

final class _AgentRecord {
  _AgentRecord({required this.handle, required this.config});

  final AgentHandle handle;
  final StreamController<AgentRuntimeEvent> events =
      StreamController.broadcast();
  AgentConfig config;
  AgentUsage? usage;
  _Turn? turn;
  Completer<AgentCloseOutcome>? closing;

  bool get retiring => closing != null;

  bool get isRunning {
    final current = turn;
    return current != null && current.logic.value is! TerminalState;
  }
}

final class _SubmissionGate implements LaunchAuthority {
  const _SubmissionGate(this.context, this.requirements, this.entries);

  final SubmissionContext? context;
  final SubmissionRequirements? requirements;
  final List<TranscriptEntry> entries;

  @override
  bool get current =>
      (requirements?.current ?? true) && (context?.launch(entries) ?? true);
}

final class _Turn {
  _Turn({required this.logic, required this.binding});

  final AgentTurnLogic logic;
  final LogicBlockBinding<AgentTurnState> binding;
  StreamSubscription<CompletionEvent>? subscription;
  CancellationTokenSource? cancellation;
  LaunchPermit? _permit;

  LaunchPermit permit(
    SubmissionContext? context,
    SubmissionRequirements? requirements,
    List<TranscriptEntry> entries,
  ) => _permit = LaunchPermit(_SubmissionGate(context, requirements, entries));
  var _disposed = false;

  CancellationToken beginWork() {
    abortWork();
    cancellation = CancellationTokenSource();
    return cancellation!.token;
  }

  Future<void> prepare<T extends AgentTurnInput>(
    Future<T> Function(CancellationToken token) work,
  ) async {
    final token = beginWork();
    final T result;
    try {
      result = await work(token);
    } on Object {
      if (!token.isCancellationRequested) {
        logic.input(const SubmissionPreparationFailed());
      }
      return;
    }
    if (!token.isCancellationRequested) logic.input<T>(result);
  }

  Future<void> acknowledge(
    SubmissionAccepted work,
    SubmissionContext context,
  ) async {
    final stream = subscription!..pause();
    var saved = false;
    try {
      saved = await context.accept(work.entries);
    } on Object {
      // Failed acknowledgments terminate this attempt without replay.
    }
    if (!identical(stream, subscription)) return;
    logic.input(
      SubmissionAcknowledged(work.completionId, work.first, saved: saved),
    );
    if (saved) stream.resume();
  }

  void abortWork() {
    _permit?.expire();
    cancellation?.cancel();
    unawaited(subscription?.cancel());
    subscription = null;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    abortWork();
    binding.dispose();
    logic
      ..stop()
      ..dispose();
  }
}
