import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_session.dart';
import 'package:agent_repository/src/agent/agent_stop_result.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:prompt_builder/prompt_builder.dart';

/// How a run that ended this way leaves its subagent.
extension RunOutcomeStatus on RunOutcome {
  SubagentStatus get subagentStatus => switch (this) {
    RunFinished() => SubagentStatus.completed,
    RunFailed() || RunStopped() => SubagentStatus.failed,
  };
}

/// One subagent on the roster: its session, name, live status, and whether
/// it was stopped.
@model
@PartOf(AgentRepository)
class Subagent {
  Subagent({
    required this.id,
    required this.parent,
    required this.session,
    required this.name,
    this.persistent = false,
  });

  final AgentSessionId id;

  /// The agent that started this one, which hears how its run ended.
  final AgentSessionId parent;
  final AgentSession session;
  final AgentName name;
  final bool persistent;
  SubagentStatus status = SubagentStatus.running;
  bool stopped = false;

  /// Whether it leaves the roster once its run is over, giving up its name
  /// right away.
  bool leaving = false;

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

  /// The detached run driving this subagent to settlement.
  late final Future<void> run;
  late final _disconnected = Completer<void>();
  Future<void> get disconnected => _disconnected.future;

  void disconnect() {
    leaving = true;
    stopped = true;
    session.followUps.clear();
    _disconnected.complete();
  }

  bool get isRunning => status == SubagentStatus.running;

  bool get acceptsMessages => isRunning && !stopped && !leaving;

  SubagentSummary get summary => SubagentSummary(
    id: id,
    name: name,
    status: status,
    headline: headline,
    persistent: persistent,
  );
}

/// The subagents alive in this app, keyed by id, and their lifecycle from
/// joining to leaving.
@model
@PartOf(AgentRepository)
class SubagentRoster {
  final Map<AgentSessionId, Subagent> _subagents = {};
  final _controller = StreamController<List<SubagentSummary>>.broadcast();

  /// Emits the roster each time it changes.
  Stream<List<SubagentSummary>> get stream => _controller.stream;

  /// The roster right now.
  List<SubagentSummary> get summaries => List.unmodifiable(
    _subagents.values.map((subagent) => subagent.summary),
  );

  bool get hasRunning => _tasks.any((agent) => agent.isRunning);

  Iterable<Subagent> get _tasks =>
      _subagents.values.where((sub) => !sub.persistent);

  Iterable<AgentSessionId> get ids => _subagents.keys;

  Subagent? operator [](AgentSessionId id) => _subagents[id];

  /// The subagent called [name], if one is on the roster.
  Subagent? named(AgentName name) {
    for (final subagent in _subagents.values) {
      if (subagent.name == name && !subagent.leaving) return subagent;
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

  /// Records how [subagent]'s run ended.
  void settle(Subagent subagent, SubagentStatus status) {
    subagent.status = status;
    _emit();
  }

  /// Cancels a running subagent's turn, and drops what it has waiting, so its
  /// run settles as stopped.
  AgentStopResult stop(AgentSessionId id) => _stop(_subagents[id]);

  /// Stops every subagent [parent] started that is still running.
  AgentStopResult stopStartedBy(AgentSessionId parent) {
    final stopping = [
      for (final subagent in _subagents.values)
        if (subagent.parent == parent) _stop(subagent),
    ].whereType<AgentStopping>();
    return stopping.isEmpty ? const AgentNotRunning() : const AgentStopping();
  }

  AgentStopResult _stop(Subagent? subagent) {
    if (subagent == null ||
        subagent.persistent ||
        !subagent.isRunning ||
        subagent.stopped) {
      return const AgentNotRunning();
    }
    subagent.stopped = true;
    subagent.session
      ..holdUpdates(hold: true)
      ..followUps.clear()
      ..cancel();
    return const AgentStopping();
  }

  /// Each of [ids] on the roster leaves it once its run is over.
  void forgetWhenSettled(Iterable<AgentSessionId> ids) {
    for (final subagent in ids.map((id) => _subagents[id]).nonNulls) {
      if (subagent.persistent || subagent.leaving) continue;
      subagent.leaving = true;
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

  Future<void> removeParticipant(Subagent subagent) => _forget(subagent);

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
    _subagents.values.forEach(_stop);
    await Future.wait([for (final subagent in _subagents.values) subagent.run]);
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
