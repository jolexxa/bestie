import 'dart:async';

import 'package:built_in_server_client/src/built_in_server_client.dart';
import 'package:built_in_server_client/src/built_in_server_link.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

/// One agent runtime's leases on the local server, held over the owner
/// session, with the pool the session reports.
@PartOf(BuiltInServerClient)
final class BuiltInAgentSessions implements AgentSessions {
  BuiltInAgentSessions({required BuiltInServerLink link}) : _link = link {
    _snapshots = link.poolSnapshots.listen(
      (snapshot) => _reports.add(reportOf(snapshot)),
    );
  }

  final BuiltInServerLink _link;
  var _closing = false;
  final _reports = StreamController<AgentPoolReport>.broadcast();
  late final StreamSubscription<PoolSnapshotEvent> _snapshots;

  @override
  Stream<AgentPoolReport> get pool => _reports.stream;

  @override
  Future<AgentSessionResult> open(AgentIdentity agent) => _closing
      ? Future.value(const AgentSessionFailed(message: 'Sessions are closing.'))
      : _link.openLease(this, agent);

  @override
  Future<AgentCloseOutcome> close(AgentIdentity agent) =>
      _link.closeLease(this, agent.id);

  @override
  Future<AgentCloseOutcome> dispose() async {
    _closing = true;
    final result = await _link.releaseLeases(this);
    if (result.confirmed) {
      await _snapshots.cancel();
      await _reports.close();
    }
    return result;
  }

  /// The pool as the provider reads it: subagent and borrowed claims are what
  /// the primary cannot use.
  static AgentPoolReport reportOf(PoolSnapshotEvent snapshot) =>
      AgentPoolReport(
        contextSize: snapshot.contextSize,
        reservedTokens: snapshot.agents
            .where((agent) => agent.kind == AgentLeaseKind.subagent)
            .fold(
              snapshot.borrowedTokens,
              (reserved, agent) => reserved + agent.claimedTokens,
            ),
        agents: [
          for (final agent in snapshot.agents)
            AgentPoolEntry(
              agent: AgentIdentity(
                id: agent.id,
                kind: switch (agent.kind) {
                  AgentLeaseKind.primary => AgentIdentityKind.primary,
                  AgentLeaseKind.subagent => AgentIdentityKind.subagent,
                },
              ),
              claimedTokens: agent.claimedTokens,
              usedTokens: agent.usedTokens,
              pendingTokens: agent.pendingTokens,
            ),
        ],
      );
}
