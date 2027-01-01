part of 'agent_session.dart';

/// Where a session is between an agent attaching and letting go.
sealed class _Phase {
  const _Phase();

  /// The agent driving the session, while one is.
  _AttachedAgent? get driver;
}

/// No agent; the conversation stays and turns are refused.
final class _Detached extends _Phase {
  const _Detached();

  @override
  _AttachedAgent? get driver => null;
}

/// Where the session rests between turns. The same admission state decides
/// whether a running turn can consume waiting messages at a breakpoint.
sealed class _AtRest extends _Phase {
  const _AtRest(this.driver);

  @override
  final _AttachedAgent driver;

  _AtRest withHold({required bool hold}) => switch (this) {
    _Ready() when hold => _Holding(driver),
    _Holding() when !hold => _Ready(driver),
    _ => this,
  };

  FollowUpQueueState? take(FollowUpQueue queue);
}

final class _Ready extends _AtRest {
  const _Ready(super.driver);

  @override
  FollowUpQueueState? take(FollowUpQueue queue) =>
      queue.isEmpty ? null : queue.drain();
}

final class _Holding extends _AtRest {
  const _Holding(super.driver);

  @override
  FollowUpQueueState? take(FollowUpQueue queue) => null;
}

/// Changing admission leaves the current operation's identity intact.
sealed class _Busy extends _Phase {
  _Busy(this.next);
  _AtRest next;

  @override
  _AttachedAgent get driver => next.driver;
}

final class _Admitting extends _Busy {
  _Admitting(super.next);
  final done = Completer<void>();
  bool cancelled = false;
}

/// A turn was just cancelled and the runtime has yet to finish stopping it;
/// the next turn waits for that.
final class _Settling extends _Busy {
  _Settling(super.next, this.cancelling);

  final Future<void> cancelling;
}

final class _InTurn extends _Busy {
  _InTurn(super.next, this.owner, this.turn);

  final AgentSession owner;
  final _OpenTurn turn;
  late final submission = _Submission(this);

  void revoke() {
    owner._notifications.withdrawOffer();
    submission.revoke();
  }
}

/// The runtime may keep the context after the turn. Revocation releases the
/// session, runtime driver, history and previous admissions together.
final class _Submission implements SubmissionContext {
  _Submission(this._phase);

  _InTurn? _phase;
  bool get active => _phase != null;
  final _admissions = <TranscriptEntryId, Future<StepAdmission>>{};

  void revoke() {
    _phase = null;
    _admissions.clear();
  }

  @override
  Future<StepAdmission> admit(TranscriptEntryId stepId) {
    final phase = _phase;
    if (phase == null) return Future.value(const StepRefused('Turn closed.'));
    return _admissions.putIfAbsent(stepId, () => phase.owner._admitStep(phase));
  }

  @override
  SubmissionRequirements requirements(List<TranscriptEntry> window) =>
      RequiredInputs.inWindow(_phase?.owner._required ?? const {}, window);

  @override
  List<TranscriptEntry> pending(Iterable<TranscriptEntryId> activeIds) =>
      _phase?.owner._notifications.pending(activeIds) ?? const [];

  @override
  bool launch(List<TranscriptEntry> entries) {
    final phase = _phase;
    return phase != null &&
        phase.turn.attempt.canLaunch &&
        phase.owner._notifications.isCurrent(entries);
  }

  @override
  Future<bool> accept(List<TranscriptEntry> entries) async {
    final phase = _phase;
    if (phase == null) return false;
    await phase.owner._session.resumed;
    if (_phase == null || !phase.turn.attempt.canLaunch) return false;
    return phase.owner._notifications.accept(entries).length == entries.length;
  }
}

/// What a session holds for one turn, from its start until it is committed.
final class _OpenTurn {
  _OpenTurn({
    required this.attempt,
    required this.sequence,
    required this.events,
    required this.rows,
  });

  final Turn attempt;
  Future<void>? dispatch;
  final int sequence;
  final StreamSubscription<AgentRuntimeEvent> events;

  final TurnRows rows;
  TurnProjector get projector => rows.projector;
}

/// What a session holds while an agent is attached to it.
final class _AttachedAgent {
  _AttachedAgent({
    required this.agent,
    required this.options,
    required this.toolDefinitions,
    required this.compactionPromptContentBuilder,
    required this.runningSubagents,
  });

  final Agent agent;
  final ToolDefinitions toolDefinitions;

  /// Resolves the compaction summarizer's prompt content fresh each time the
  /// agent pauses for it.
  final CompactionPromptContentBuilder compactionPromptContentBuilder;

  /// The subagents this agent started that are still at work, read when a
  /// compaction needs them.
  List<RunningSubagent> runningSubagents;

  /// What turns run under, remembered from the last submission so a turn
  /// started by a report alone runs the same way.
  TurnOptions options;
}
