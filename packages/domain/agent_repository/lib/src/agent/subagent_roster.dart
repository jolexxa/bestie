import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_stop_result.dart';
import 'package:agent_repository/src/agent/session_role.dart';
import 'package:agent_repository/src/agent/subagent_read.dart';
import 'package:agentic_session/agentic_session.dart';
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

  SubagentSummary get summary;

  /// What [summary] says it is up to.
  String? headline;

  StreamSubscription<String?>? _watching;

  /// Stops following the session, then disposes it.
  Future<void> dispose() async {
    await _watching?.cancel();
    await session.dispose();
  }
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

/// Reserves a worker's identity until startup succeeds or its late lease
/// has been returned. A stop cannot cancel the runtime's open request.
@PartOf(AgentRepository)
final class WorkerReservation {
  WorkerReservation(this.id, this.parent, this.name, this.assignmentId);

  final String assignmentId;

  final AgentSessionId id;
  final AgentSessionId parent;
  final AgentName name;
  final _released = Completer<void>();
  bool _stopped = false;
  bool get stopped => _stopped;

  AgentStopResult _stop() {
    if (_stopped) return const AgentNotRunning();
    _stopped = true;
    return const AgentStopping();
  }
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
  TaskWorker(
    AgentSession session,
    AgentName name,
    this.parent, {
    required this.task,
  }) : super(session, name, SessionRole.worker);

  final AgentSessionId parent;
  final String task;
  String get assignmentId => session.assignmentId ?? id;

  final _released = Completer<void>();
  _WorkerPhase _phase = _WorkerPhase.starting;

  @override
  WorkerSummary get summary => WorkerSummary(
    id: id,
    name: name,
    headline: headline,
    status: status,
    assignmentId: assignmentId,
  );

  WorkerStatus get status => switch (_phase) {
    _WorkerPhase.starting ||
    _WorkerPhase.running ||
    _WorkerPhase.stopping ||
    _WorkerPhase.abandoning => WorkerStatus.running,
    _WorkerPhase.completed => WorkerStatus.completed,
    _WorkerPhase.failed || _WorkerPhase.abandoned => WorkerStatus.failed,
  };

  bool get isRunning => status == WorkerStatus.running;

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

  Future<AgentStopResult> _stop(ToolCallIdentity? caller) async {
    final previous = _phase;
    _phase = _WorkerPhase.stopping;
    if (await session.requestStop(caller: caller)) return const AgentStopping();
    if (_phase == _WorkerPhase.stopping) _phase = previous;
    return const AgentNotRunning();
  }

  void _abandon() {
    if (isRunning) {
      _phase = _WorkerPhase.abandoning;
      session.freeze();
      session.followUps.clear();
    } else {
      _phase = _WorkerPhase.abandoned;
    }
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
        if (phase != ConversationPhase.idle || session.busy) return null;
        if (session.failure case final failure?) {
          _phase = _WorkerPhase.failed;
          return RunFailed(summary: failure.summary);
        }
        if (!session.isAtRest) return null;
        _phase = _WorkerPhase.completed;
        return RunFinished(
          tokens: SubagentReadView.answer(session.answerEntries).tokens,
        );
      case _WorkerPhase.stopping:
      case _WorkerPhase.abandoning:
        if (phase != ConversationPhase.idle || session.busy) return null;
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
  VoiceParticipant(AgentSession session, this.number)
    : super(session, voiceAgentName, SessionRole.voice);

  static const _prefix = 'voice-';
  static AgentSessionId newId() => '$_prefix${const Uuid().v7()}';

  final int number;
  VoiceStatus _status = VoiceStatus.active;

  @override
  bool get acceptsMessages => _status == VoiceStatus.active;

  @override
  VoiceSummary get summary => VoiceSummary(
    id: id,
    callNumber: number,
    headline: headline,
    status: _status,
  );
}

/// The subagents alive in this app, keyed by id, and their lifecycle from
/// joining to leaving.
@PartOf(AgentRepository)
final class SubagentRoster {
  final Map<AgentSessionId, Subagent> _subagents = {};
  final _starting = <AgentSessionId, WorkerReservation>{};
  final _retiring = <TaskWorker, Future<void>>{};
  final _controller = StreamController<List<SubagentSummary>>.broadcast();
  final _work = StreamController<void>.broadcast(sync: true);
  int _callCount = 0;

  /// Emits the roster each time it changes.
  Stream<List<SubagentSummary>> get stream => _controller.stream;

  /// The roster right now.
  List<SubagentSummary> get summaries => List.unmodifiable(
    _subagents.values.map((subagent) => subagent.summary),
  );

  bool get hasRunning => tasks.any((agent) => agent.isRunning);

  /// A settled worker no longer accepts messages, but its lease is still
  /// outstanding until the runtime acknowledges disposal.
  bool get hasOutstandingWork =>
      _starting.isNotEmpty ||
      tasks.any((worker) => !worker._released.isCompleted) ||
      _retiring.isNotEmpty;

  /// Includes starts and releases without a visible roster change.
  Stream<void> get workChanges => _work.stream;

  bool hasWorkFor(AgentSessionId parent) =>
      _starting.values.any(
        (start) => start.parent == parent && !start.stopped,
      ) ||
      tasks.any((worker) => worker.parent == parent && worker.acceptsMessages);

  bool canWake(String id) {
    if (_starting.containsKey(id)) return false;
    return switch (_subagents[id]) {
      null => true,
      final TaskWorker task => task._released.isCompleted && !task.leaving,
      _ => false,
    };
  }

  Future<void> retirePrevious(String id) async {
    if (_subagents[id] case final TaskWorker worker) await _retire(worker);
  }

  bool reserves(AgentName name) =>
      _starting.values.any((start) => start.name == name);

  WorkerReservation reserve(
    AgentSessionId id,
    AgentSessionId parent,
    AgentName name, {
    required String assignmentId,
  }) {
    final start = WorkerReservation(id, parent, name, assignmentId);
    _starting[id] = start;
    _work.add(null);
    return start;
  }

  void finishStart(WorkerReservation start) {
    _starting.remove(start.id);
    start._released.complete();
    _work.add(null);
  }

  void cancelStarts() {
    for (final start in _starting.values) {
      start._stop();
    }
  }

  void released(TaskWorker worker) {
    worker._released.complete();
    _work.add(null);
    _emit();
  }

  Iterable<TaskWorker> get tasks => _subagents.values.whereType<TaskWorker>();

  Iterable<AgentSessionId> get ids => _subagents.keys;

  Subagent? operator [](AgentSessionId id) => _subagents[id];

  bool owns(AgentSessionId id) =>
      _starting.containsKey(id) ||
      switch (_subagents[id]) {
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
    for (final subagent in tasks)
      if (subagent.parent == parent && subagent.isRunning && !subagent.leaving)
        RunningSubagent(name: subagent.name, task: subagent.task),
  ];

  void add(Subagent subagent) {
    _subagents[subagent.id] = subagent;
    subagent
      ..headline = subagent.session.headline
      .._watching = subagent.session.headlines.listen((headline) {
        subagent.headline = headline;
        _emit();
      });
    _emit();
  }

  /// Close admission and publish settlement in the same event delivery.
  RunOutcome? advance(TaskWorker worker, ConversationPhase phase) {
    final result = worker._advance(phase);
    if (result != null) _emit();
    return result;
  }

  Future<AgentStopResult> stop(
    String assignmentId, {
    ToolCallIdentity? caller,
  }) async {
    for (final start in _starting.values) {
      if (start.assignmentId == assignmentId && caller == null) {
        return start._stop();
      }
    }
    for (final worker in tasks) {
      if (worker.assignmentId != assignmentId || !worker.acceptsMessages) {
        continue;
      }
      return worker._stop(caller);
    }
    return const AgentNotRunning();
  }

  /// Capture assignment IDs before any asynchronous stop can change the roster.
  Future<AgentStopResult> stopStartedBy(AgentSessionId parent) async {
    final assignments = [
      for (final start in _starting.values)
        if (start.parent == parent) start.assignmentId,
      for (final worker in tasks)
        if (worker.parent == parent) worker.assignmentId,
    ];
    final results = await Future.wait(assignments.map(stop));
    return results.whereType<AgentStopping>().isEmpty
        ? const AgentNotRunning()
        : const AgentStopping();
  }

  /// Each of [ids] on the roster leaves it once its run is over.
  void forgetWhenSettled(Iterable<AgentSessionId> ids) {
    for (final id in ids) {
      _starting[id]?._stop();
      final subagent = _subagents[id];
      if (subagent is! TaskWorker || subagent.leaving) continue;
      subagent._abandon();
      unawaited(_retire(subagent));
    }
  }

  /// A history change may allow a new worker to reuse the ID before the
  /// abandoned worker has stopped. Each worker owns its own cleanup.
  Future<void> _retire(TaskWorker worker) {
    final retired = _retiring[worker] ??= _forget(worker).whenComplete(() {
      unawaited(_retiring.remove(worker));
      _work.add(null);
      _emit();
    });
    _work.add(null);
    return retired;
  }

  Future<void> _forget(TaskWorker subagent) async {
    await subagent._released.future;
    if (identical(_subagents[subagent.id], subagent)) {
      _subagents.remove(subagent.id);
      _emit();
    }
    await subagent.dispose();
  }

  VoiceParticipant joinVoice(AgentSession session) {
    final participant = VoiceParticipant(session, ++_callCount);
    add(participant);
    return participant;
  }

  void ending(VoiceParticipant participant) {
    participant._status = VoiceStatus.ending;
    _emit();
  }

  void ended(VoiceParticipant participant) {
    participant._status = VoiceStatus.ended;
    if (_subagents.containsKey(participant.id)) _emit();
  }

  Future<VoiceDismissal> dismissVoice(AgentSessionId id) async {
    final row = _subagents[id];
    if (row is! VoiceParticipant || row._status != VoiceStatus.ended) {
      return VoiceDismissal.unavailable;
    }
    _subagents.remove(id);
    _emit();
    await row.dispose();
    return VoiceDismissal.dismissed;
  }

  /// Empties the roster once nothing on it is still running, so a live roster
  /// is never pulled out from under anyone.
  Future<void> clearSettled() async {
    if (hasRunning) return;
    await Future.wait(tasks.map(_retire));
  }

  /// Immediately remove old workers' authority and wait for their journals.
  Future<void> abandonAll() async {
    forgetWhenSettled(ids);
    await Future.wait(_retiring.values);
  }

  /// Wait for every worker lease, including late starts and workers already
  /// leaving the roster.
  Future<void> drain() async {
    cancelStarts();
    await Future.wait([
      for (final start in _starting.values) start._released.future,
      abandonAll(),
    ]);
  }

  /// Disposes every session and closes the stream. Idempotent.
  Future<void> dispose() async {
    if (_controller.isClosed) return;
    await _disposeSessions(_takeAll());
    await _work.close();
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
