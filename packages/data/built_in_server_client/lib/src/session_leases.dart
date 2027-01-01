import 'package:built_in_server_client/src/built_in_server_client.dart';
import 'package:built_in_server_client/src/models/built_in_server_connection.dart';
import 'package:built_in_server_client/src/server_api.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:intentions/intentions.dart';

/// Leases held over one owner session. Serializing requests keeps an opening
/// allocation reachable when its holder concurrently requests cleanup.
@PartOf(BuiltInServerClient)
final class SessionLeases {
  SessionLeases({required ServerApi api, required BuiltInServerAttached owner})
    : _api = api,
      _owner = owner;

  final ServerApi _api;
  final BuiltInServerAttached _owner;
  final _holders = <String, _Allocation>{};
  Future<void> _requests = Future.value();

  Future<AgentSessionResult> open(Object holder, AgentIdentity agent) =>
      _inOrder(() async {
        final existing = _holders[agent.id];
        if (existing != null &&
            (!identical(existing.holder, holder) || existing.retiring)) {
          return const AgentSessionFailed(
            message: 'Allocation is already in use.',
          );
        }
        final opened = await _api.openLease(_owner, agent);
        if (opened is AgentSessionOpened) {
          _holders[agent.id] = _Allocation(holder, agent);
        } else if (opened is AgentSessionFailed && opened.uncertain) {
          _holders[agent.id] = _Allocation(holder, agent)..retiring = true;
        }
        return opened;
      });

  Future<AgentCloseOutcome> close(Object holder, String agentId) =>
      _inOrder(() async {
        final lease = _holders[agentId];
        if (lease == null) return const AgentLeaseUnknown();
        if (!identical(lease.holder, holder)) {
          return const AgentCloseFailed(
            message: 'Allocation belongs to another holder.',
          );
        }
        return _close(lease);
      });

  Future<AgentCloseOutcome> _close(_Allocation lease) async {
    lease.retiring = true;
    final result = await _api.closeLease(_owner, lease.agent.id);
    if (result.confirmed) _holders.remove(lease.agent.id);
    return result;
  }

  Future<AgentCloseOutcome> closeAll(Object holder) => _inOrder(() async {
    final held = _holders.values
        .where((lease) => identical(lease.holder, holder))
        .toList();
    AgentCloseOutcome result = const AgentLeaseClosed();
    for (final kind in [
      AgentIdentityKind.subagent,
      AgentIdentityKind.primary,
    ]) {
      for (final lease in held.where((lease) => lease.agent.kind == kind)) {
        result = result.combine(await _close(lease));
      }
      if (!result.confirmed) break;
    }
    return result;
  });

  Future<T> _inOrder<T>(Future<T> Function() request) {
    final result = _requests.then((_) => request());
    _requests = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

final class _Allocation {
  _Allocation(this.holder, this.agent);

  final Object holder;
  final AgentIdentity agent;
  bool retiring = false;
}
