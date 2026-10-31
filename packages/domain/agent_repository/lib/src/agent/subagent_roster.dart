import 'dart:async';

import 'package:agent_repository/src/agent/agent_repository.dart';
import 'package:agent_repository/src/agent/agent_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// One subagent on the roster: its session, title, live status, and whether
/// it was stopped.
@model
@PartOf(AgentRepository)
class Subagent {
  Subagent({required this.id, required this.session, required this.title});

  final AgentSessionId id;
  final AgentSession session;
  final String title;
  SubagentStatus status = SubagentStatus.running;
  bool stopped = false;

  /// The detached run driving this subagent to settlement.
  late final Future<void> run;

  bool get isRunning => status == SubagentStatus.running;

  SubagentSummary get summary =>
      SubagentSummary(id: id, title: title, status: status);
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

  Iterable<AgentSessionId> get ids => _subagents.keys;

  Subagent? operator [](AgentSessionId id) => _subagents[id];

  void add(Subagent subagent) {
    _subagents[subagent.id] = subagent;
    _emit();
  }

  /// Records how [subagent]'s run ended.
  void settle(Subagent subagent, SubagentStatus status) {
    subagent.status = status;
    _emit();
  }

  /// Cancels a running subagent's turn, and drops what it has waiting, so its
  /// run settles as stopped.
  void stop(AgentSessionId id) => _stop(_subagents[id]);

  void _stop(Subagent? subagent) {
    if (subagent == null || !subagent.isRunning) return;
    subagent.stopped = true;
    subagent.session
      ..followUps.clear()
      ..cancel();
  }

  /// Each of [ids] on the roster leaves it once its run is over.
  void forgetWhenSettled(Iterable<AgentSessionId> ids) {
    for (final subagent in ids.map((id) => _subagents[id]).nonNulls) {
      unawaited(subagent.run.then((_) => _forget(subagent)));
    }
  }

  Future<void> _forget(Subagent subagent) async {
    if (!identical(_subagents[subagent.id], subagent)) return;
    _subagents.remove(subagent.id);
    await subagent.session.dispose();
    _emit();
  }

  /// Empties the roster once nothing on it is still running, so a live roster
  /// is never pulled out from under anyone.
  Future<void> clearSettled() async {
    if (_subagents.isEmpty || _subagents.values.any((sub) => sub.isRunning)) {
      return;
    }
    await _clear();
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
    for (final subagent in _subagents.values) {
      await subagent.session.dispose();
    }
    _subagents.clear();
    _emit();
  }

  /// Disposes every session and closes the stream. Idempotent.
  Future<void> dispose() async {
    if (_controller.isClosed) return;
    for (final subagent in _subagents.values) {
      await subagent.session.dispose();
    }
    _subagents.clear();
    await _controller.close();
  }

  void _emit() {
    if (!_controller.isClosed) _controller.add(summaries);
  }
}
