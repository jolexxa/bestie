import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_session.dart';
import 'package:agent_repository/src/agent/agent_stop_result.dart';
import 'package:agent_repository/src/agent/session_role.dart';
import 'package:agent_repository/src/agent/subagent_read.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:prompt_builder/prompt_builder.dart';
import 'package:uuid/uuid.dart';

/// An address on the current roster. A historical sender has no session.
@PartOf(AgentRepository)
sealed class SessionMember {
  SessionMember(this.session, this.name, this.role);

  final AgentSession session;
  final AgentName name;
  final SessionRole role;

  AgentSessionId get id => session.id;
  bool get acceptsMessages => true;
}

@PartOf(AgentRepository)
final class PrimaryMember extends SessionMember {
  PrimaryMember(AgentSession session)
    : super(session, primaryAgentName, SessionRole.primary);
}

@PartOf(AgentRepository)
sealed class Subagent extends SessionMember {
  Subagent(super.session, super.name, super.role);

  SubagentStatus get status;

  /// What [summary] says it is up to.
  String? headline;

  StreamSubscription<void>? _watching;

  /// Keeps [headline] in step with the session, calling [onMoved] each time
  /// it changes.
  void followHeadline(void Function() onMoved) {
    headline = session.headline;
    _watching = session.stream.listen((_) {
      final latest = session.headline;
      if (latest == headline) return;
      headline = latest;
      onMoved();
    });
  }

  /// Stops following the session, then disposes it.
  Future<void> dispose() async {
    await _watching?.cancel();
    await session.dispose();
  }

  SubagentSummary get summary => SubagentSummary(
    id: id,
    name: name,
    status: status,
    headline: headline,
    persistent: this is VoiceParticipant,
  );
}

/// A running worker offers activity only. A finished worker offers committed
/// history and any jobs still running on its behalf.
@model
sealed class WorkerView {
  const WorkerView();
}

@model
final class WorkerUnavailable extends WorkerView {
  const WorkerUnavailable();
}

@model
final class WorkerActive extends WorkerView {
  const WorkerActive(this.state);
  final ConversationState state;
}

@model
final class WorkerSettled extends WorkerView {
  const WorkerSettled(this.entries);
  final List<ConversationEntry> entries;
}

@model
final class WorkerArchived extends WorkerView {
  const WorkerArchived();
}

/// Abandoned work gives up its name immediately and settles silently.
enum _WorkerPhase {
  starting,
  running,
  stopping,
  abandoning,
  completed,
  failed,
  abandoned,
}

@PartOf(AgentRepository)
final class TaskWorker extends Subagent {
  TaskWorker(AgentSession session, AgentName name, this.parent)
    : super(session, name, SessionRole.worker);

  final AgentSessionId parent;
  late final Future<void> run;
  _WorkerPhase _phase = _WorkerPhase.starting;

  @override
  SubagentStatus get status => switch (_phase) {
    _WorkerPhase.starting ||
    _WorkerPhase.running ||
    _WorkerPhase.stopping ||
    _WorkerPhase.abandoning => SubagentStatus.running,
    _WorkerPhase.completed => SubagentStatus.completed,
    _WorkerPhase.failed || _WorkerPhase.abandoned => SubagentStatus.failed,
  };

  bool get isRunning => status == SubagentStatus.running;

  bool get leaving =>
      _phase == _WorkerPhase.abandoning || _phase == _WorkerPhase.abandoned;

  @override
  bool get acceptsMessages =>
      _phase == _WorkerPhase.starting || _phase == _WorkerPhase.running;

  WorkerView get view => switch (_phase) {
    _WorkerPhase.starting ||
    _WorkerPhase.running ||
    _WorkerPhase.stopping => WorkerActive(session.state),
    _WorkerPhase.completed ||
    _WorkerPhase.failed => WorkerSettled(session.transcript.entries),
    _WorkerPhase.abandoning ||
    _WorkerPhase.abandoned => const WorkerUnavailable(),
  };

  void _stop() {
    _phase = _WorkerPhase.stopping;
    session
      ..holdUpdates(hold: true)
      ..followUps.clear()
      ..cancel();
  }

  void _abandon() {
    if (acceptsMessages) _stop();
    _phase = isRunning ? _WorkerPhase.abandoning : _WorkerPhase.abandoned;
  }

  /// The opening message may publish idle before the first turn. Stopping
  /// during startup must still settle, even without an active event.
  RunOutcome? _advance(ConversationPhase phase) {
    switch (_phase) {
      case _WorkerPhase.starting:
        if (phase == ConversationPhase.turnInFlight) {
          _phase = _WorkerPhase.running;
        }
        return null;
      case _WorkerPhase.running:
        if (phase != ConversationPhase.idle || !session.isAtRest) return null;
        if (session.failure case final failure?) {
          _phase = _WorkerPhase.failed;
          return RunFailed(summary: failure.summary);
        }
        _phase = _WorkerPhase.completed;
        return RunFinished(
          tokens: SubagentReadView.answer(session.transcript.entries).tokens,
        );
      case _WorkerPhase.stopping:
      case _WorkerPhase.abandoning:
        if (phase != ConversationPhase.idle) return null;
        _phase = leaving ? _WorkerPhase.abandoned : _WorkerPhase.failed;
        return const RunStopped();
      case _WorkerPhase.completed:
      case _WorkerPhase.failed:
      case _WorkerPhase.abandoned:
        return null;
    }
  }

  /// Participant journals stay private even when the roster is gone.
  static bool allowsId(AgentSessionId id) =>
      id != primaryAgentSessionId && !id.startsWith(VoiceParticipant._prefix);
}

@PartOf(AgentRepository)
final class VoiceParticipant extends Subagent {
  VoiceParticipant(AgentSession session)
    : super(session, voiceAgentName, SessionRole.voice);

  static const _prefix = 'voice-';
  static AgentSessionId newId() => '$_prefix${const Uuid().v7()}';

  @override
  SubagentStatus get status => SubagentStatus.running;
}

/// The subagents alive in this app, keyed by id, and their lifecycle from
/// joining to leaving.
@PartOf(AgentRepository)
final class SubagentRoster {
  final Map<AgentSessionId, Subagent> _subagents = {};
  final _controller = StreamController<List<SubagentSummary>>.broadcast();

  /// Emits the roster each time it changes.
  Stream<List<SubagentSummary>> get stream => _controller.stream;

  /// The roster right now.
  List<SubagentSummary> get summaries => List.unmodifiable(
    _subagents.values.map((subagent) => subagent.summary),
  );

  bool get hasRunning => _tasks.any((agent) => agent.isRunning);

  Iterable<TaskWorker> get _tasks => _subagents.values.whereType<TaskWorker>();

  Iterable<AgentSessionId> get ids => _subagents.keys;

  Subagent? operator [](AgentSessionId id) => _subagents[id];

  bool owns(AgentSessionId id) => switch (_subagents[id]) {
    null || TaskWorker(leaving: true) => false,
    _ => true,
  };

  WorkerView workerView(AgentSessionId id) => switch (_subagents[id]) {
    TaskWorker(:final view) => view,
    null when TaskWorker.allowsId(id) => const WorkerArchived(),
    _ => const WorkerUnavailable(),
  };

  /// The subagent called [name], if one is on the roster.
  Subagent? named(AgentName name) {
    for (final subagent in _subagents.values) {
      if (subagent is TaskWorker && subagent.leaving) continue;
      if (subagent.name == name) return subagent;
    }
    return null;
  }

  /// The subagents [parent] started that are still at work, staying behind.
  List<RunningSubagent> runningOf(AgentSessionId parent) => [
    for (final subagent in _tasks)
      if (subagent.parent == parent && subagent.isRunning && !subagent.leaving)
        RunningSubagent(name: subagent.name, headline: subagent.headline),
  ];

  void add(Subagent subagent) {
    _subagents[subagent.id] = subagent;
    subagent.followHeadline(_emit);
    _emit();
  }

  /// Close admission and publish settlement in the same event delivery.
  RunOutcome? advance(TaskWorker worker, ConversationPhase phase) {
    final result = worker._advance(phase);
    if (result != null) _emit();
    return result;
  }

  /// Cancels a running subagent's turn, and drops what it has waiting, so its
  /// run settles as stopped.
  AgentStopResult stop(AgentSessionId id) => _stop(_subagents[id]);

  /// Stops every subagent [parent] started that is still running.
  AgentStopResult stopStartedBy(AgentSessionId parent) {
    final stopping = [
      for (final subagent in _tasks)
        if (subagent.parent == parent) _stop(subagent),
    ].whereType<AgentStopping>();
    return stopping.isEmpty ? const AgentNotRunning() : const AgentStopping();
  }

  AgentStopResult _stop(Subagent? subagent) {
    if (subagent is! TaskWorker || !subagent.acceptsMessages) {
      return const AgentNotRunning();
    }
    subagent._stop();
    return const AgentStopping();
  }

  /// Each of [ids] on the roster leaves it once its run is over.
  void forgetWhenSettled(Iterable<AgentSessionId> ids) {
    for (final subagent
        in ids.map((id) => _subagents[id]).whereType<TaskWorker>()) {
      if (subagent.leaving) continue;
      subagent._abandon();
      unawaited(subagent.run.then((_) => _forget(subagent)));
    }
  }

  Future<void> _forget(Subagent subagent) async {
    if (identical(_subagents[subagent.id], subagent)) {
      _subagents.remove(subagent.id);
      _emit();
    }
    await subagent.dispose();
  }

  void withdraw(VoiceParticipant participant) {
    _subagents.remove(participant.id);
    _emit();
  }

  /// Empties the roster once nothing on it is still running, so a live roster
  /// is never pulled out from under anyone.
  Future<void> clearSettled() async {
    if (hasRunning) return;
    final leaving = _tasks.toList();
    if (leaving.isEmpty) return;
    for (final sub in leaving) {
      _subagents.remove(sub.id);
    }
    _emit();
    await Future.wait(leaving.map((sub) => sub.run));
    await _disposeSessions(leaving);
  }

  /// Stops every subagent, waits for each run to settle, then empties the
  /// roster.
  Future<void> drain() async {
    if (_subagents.isEmpty) return;
    _tasks.forEach(_stop);
    await Future.wait([for (final worker in _tasks) worker.run]);
    await _clear();
  }

  Future<void> _clear() async {
    final leaving = _takeAll();
    _emit();
    await _disposeSessions(leaving);
  }

  /// Disposes every session and closes the stream. Idempotent.
  Future<void> dispose() async {
    if (_controller.isClosed) return;
    await _disposeSessions(_takeAll());
    await _controller.close();
  }

  /// Empties the roster at once, so nothing else sees a subagent on its way
  /// out.
  List<Subagent> _takeAll() {
    final leaving = [..._subagents.values];
    _subagents.clear();
    return leaving;
  }

  Future<void> _disposeSessions(List<Subagent> leaving) async {
    for (final subagent in leaving) {
      await subagent.dispose();
    }
  }

  void _emit() {
    if (!_controller.isClosed) _controller.add(summaries);
  }
}
