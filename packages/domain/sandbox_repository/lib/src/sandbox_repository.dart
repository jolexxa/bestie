import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:meta/meta.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/host_preparation.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_host.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_input.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_logic.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_output.dart';
import 'package:sandbox_repository/src/sandbox_plan.dart';
import 'package:sandbox_repository/src/sandbox_readiness.dart';

enum WriteGrantScope { session, persistent }

/// Owns the process sandbox across a session: it provisions a confinement
/// once per policy and hands the same one to every command, so the
/// provisioning cost — on Windows a synchronous ACL tree-walk over the
/// workspace — is paid once rather than per launch.
@repository
class SandboxRepository {
  /// Confines through [guard], the host's mechanism. A host that
  /// [preparesHost] has one-time grants to check first and refuses to confine
  /// until it has been warmed up.
  SandboxRepository(SandboxBackend guard, {bool preparesHost = false})
    : _guard = guard {
    _logic = SandboxReadinessLogic(
      host: _ReadinessHost(this),
      preparesHost: preparesHost,
    );
    _binding = _logic.bind()
      ..onOutput<ReadinessChanged>((_) => _publish(_logic.value.readiness));
    _logic.start();
    _readiness = BehaviorSubject.seeded(_logic.value.readiness);
  }

  final SandboxBackend _guard;
  late final SandboxReadinessLogic _logic;
  late final LogicBlockBinding<SandboxReadinessState> _binding;
  late final BehaviorSubject<SandboxReadiness> _readiness;

  _Entry? _entry;
  SandboxSpec? _sessionBase;
  List<String> _temporaryWrites = const [];
  Future<void>? _closing;
  SandboxPlan _plan = const SandboxOff();

  /// Where startup stands, as it moves.
  ValueStream<SandboxReadiness> get readiness => _readiness.stream;

  /// What was decided about confinement for this session: off until a plan
  /// is adopted, then the policy every program runs under, as last widened.
  SandboxPlan get plan => _plan;

  /// Makes [plan] the session's plan. A planned session starts provisioning
  /// its confinement in the background, or stops at
  /// [SandboxAwaitingInitialization] when the host needs its one-time grants
  /// first.
  void adopt(
    SandboxPlan plan, {
    WriteGrantScope grantScope = WriteGrantScope.persistent,
  }) {
    if (plan is! SandboxPlanned) {
      _plan = plan;
      _logic.input(const WarmUp(null));
      _publish(const SandboxReady());
      return;
    }
    final spec = plan.spec;
    _sessionBase = grantScope == WriteGrantScope.session ? spec : null;
    _temporaryWrites = _sessionBase == null
        ? const []
        : _extraWrites(_temporaryWrites, spec);
    final next = _temporaryWrites.isEmpty
        ? plan
        : SandboxPlanned(
            spec: spec.withWriteGrants(_temporaryWrites),
            failClosed: plan.failClosed,
          );
    _apply(next);
  }

  void _apply(SandboxPlanned next) {
    final previous = _plan;
    if (previous is SandboxPlanned && previous.spec == next.spec) {
      if (previous.failClosed != next.failClosed) _plan = next;
      return;
    }
    _plan = next;
    _logic.input(WarmUp(next.spec));
  }

  bool _current(SandboxSpec spec) => switch (_plan) {
    SandboxPlanned(spec: final current) => current == spec,
    SandboxOff() => false,
  };

  List<String> _extraWrites(List<String> roots, SandboxSpec base) =>
      roots.where((root) => !base.writableRoots.contains(root)).toList();

  /// Widens a planned session to [spec]: the next program runs under it.
  /// Answers with what was provisioned for it once the host has settled, or
  /// [SandboxInitializing] when the host still needs the user.
  Future<SandboxAcquisition> replan(SandboxSpec spec) => switch (_plan) {
    SandboxOff() => Future.value(
      const SandboxUnavailable('the sandbox is off'),
    ),
    SandboxPlanned(:final failClosed) => _replanWith(
      SandboxPlanned(spec: spec, failClosed: failClosed),
    ),
  };

  Future<SandboxAcquisition> _replanWith(SandboxPlanned plan) async {
    final base = _sessionBase;
    if (base != null) {
      _temporaryWrites = _extraWrites(plan.spec.writableRoots, base);
    }
    _apply(plan);
    await _logic.task;
    if (!_current(plan.spec)) return const SandboxInitializing();
    return acquire(plan.spec);
  }

  /// Puts the host's one-time grants in place, then provisions. Ignored
  /// unless the gate is showing.
  Future<void> initialize() {
    _logic.input(const Initialize());
    return _logic.task;
  }

  /// Reverses every grant, forgets every record, and warms up again. Ignored
  /// while startup work is in flight.
  Future<void> reset() {
    _logic.input(const Reset());
    return _logic.task;
  }

  /// The confinement for [spec], provisioned once and reused while the policy
  /// holds. Refuses with [SandboxInitializing] until the session has started.
  Future<SandboxAcquisition> acquire(SandboxSpec spec) {
    if (!_logic.value.acceptsAcquire) {
      return Future.value(const SandboxInitializing());
    }
    final live = _entry;
    if (live != null && live.spec == spec) return live.acquisition;

    final entry = _Entry(spec, _replace(live, spec));
    _entry = entry;
    unawaited(_forgetIfFailed(entry));
    return entry.acquisition;
  }

  /// Decides how a program should run under [plan]: confined by the sandbox
  /// provisioned for it, unconfined when the plan allows, or refused.
  Future<ConfinementDecision> confine({
    bool requirePlannedSandbox = false,
  }) async {
    while (true) {
      final requested = _plan;
      final decision = await switch (requested) {
        SandboxOff() => Future.value(const Unconfined()),
        SandboxPlanned(:final spec, :final failClosed) => _confineWith(
          spec,
          failClosed: requirePlannedSandbox || failClosed,
        ),
      };
      if (identical(requested, _plan)) return decision;
    }
  }

  Future<ConfinementDecision> _confineWith(
    SandboxSpec spec, {
    required bool failClosed,
  }) async => switch (await acquire(spec)) {
    SandboxAcquired(:final sandbox) => Confined(sandbox),
    // Refused regardless of fail-closed: the sandbox is about to be ready.
    SandboxInitializing() => ConfinementRefused(_logic.value.refusal),
    SandboxRefused(:final reason) => ConfinementRefused(reason),
    SandboxUnavailable(:final reason) => _failed(reason, failClosed),
    SandboxConsentDeclined(:final path) => _failed(
      'consent declined for $path',
      failClosed,
    ),
    SandboxProvisioningFailed(:final operation, :final reason) => _failed(
      '$operation: $reason',
      failClosed,
    ),
  };

  /// What a sandbox that could not be had means for the program: refused
  /// when the plan fails closed, else let through unconfined.
  static ConfinementDecision _failed(String reason, bool failClosed) =>
      failClosed ? ConfinementRefused(reason) : const Unconfined();

  /// Releases the live confinement, if any, then the backend's own resources.
  /// Idempotent.
  Future<void> dispose() => _closing ??= _dispose();

  Future<void> _dispose() async {
    _binding.dispose();
    _logic.dispose();
    final entry = _entry;
    _entry = null;
    try {
      if (entry != null) await _release(entry);
    } finally {
      await _revokeTemporaryWrites()
          .whenComplete(_guard.dispose)
          .whenComplete(_readiness.close);
    }
  }

  Future<void> _revokeTemporaryWrites() async {
    final base = _sessionBase;
    if (base != null && _temporaryWrites.isNotEmpty) {
      await revokeSessionWrites(base.workspaceRoot, _temporaryWrites);
    }
  }

  /// Removes temporary grants on hosts where write permissions outlive
  /// the confinement.
  @protected
  Future<void> revokeSessionWrites(
    String workspace,
    List<String> roots,
  ) async {}

  /// Whether the host's one-time grants are already in place for [spec].
  @protected
  Future<bool> hostPrepared(SandboxSpec spec) async => true;

  /// Puts the host's one-time grants in place for [spec].
  @protected
  Future<HostPreparation> prepareHost(SandboxSpec spec) async =>
      const HostPrepared();

  /// Reclaims what the host no longer needs, once the session's confinement
  /// is provisioned.
  @protected
  Future<void> reclaimHost() async {}

  /// Reverses every grant the host holds and forgets every record of them.
  @protected
  Future<void> resetHost() async {}

  /// Provisions a fresh confinement for [spec]. The extension point a
  /// platform-specialized repository overrides to drive its own grant
  /// lifecycle; the default simply asks the guard.
  @protected
  Future<SandboxAcquisition> provision(SandboxSpec spec) =>
      _guard.acquire(spec);

  Future<void> _resetSession() async {
    final live = _entry;
    _entry = null;
    if (live != null) await _release(live);
    await resetHost();
  }

  Future<SandboxAcquisition> _replace(_Entry? live, SandboxSpec spec) async {
    if (live != null) await _release(live);
    return provision(spec);
  }

  Future<void> _release(_Entry entry) async {
    if (await entry.acquisition case SandboxAcquired(:final sandbox)) {
      await _guard.release(sandbox);
    }
  }

  Future<void> _forgetIfFailed(_Entry entry) async {
    if (await entry.acquisition is! SandboxAcquired &&
        identical(_entry, entry)) {
      _entry = null;
    }
  }

  void _publish(SandboxReadiness progress) {
    final readiness = _plan is SandboxOff ? const SandboxReady() : progress;
    if (_readiness.isClosed || _readiness.value == readiness) return;
    _readiness.add(readiness);
  }
}

/// The repository as the readiness machine sees it.
class _ReadinessHost implements SandboxReadinessHost {
  _ReadinessHost(this._repository);

  final SandboxRepository _repository;

  @override
  Future<bool> hostPrepared(SandboxSpec spec) => _repository.hostPrepared(spec);

  @override
  Future<HostPreparation> prepareHost(SandboxSpec spec) =>
      _repository.prepareHost(spec);

  @override
  Future<void> provisionSession(SandboxSpec spec) => _repository.acquire(spec);

  @override
  Future<void> reclaimHost() => _repository.reclaimHost();

  @override
  Future<void> resetSession() => _repository._resetSession();
}

/// One provisioned (or provisioning) confinement, keyed by the policy that
/// asked for it, so a repeat request reuses it and a changed one evicts it.
class _Entry {
  _Entry(this.spec, this.acquisition);

  final SandboxSpec spec;
  final Future<SandboxAcquisition> acquisition;
}
