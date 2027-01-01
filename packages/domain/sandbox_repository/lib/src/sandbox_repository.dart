import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:meta/meta.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/host_preparation.dart';
import 'package:sandbox_repository/src/policy_validation.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_host.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_input.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_logic.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_output.dart';
import 'package:sandbox_repository/src/sandbox_plan.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_readiness.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';

/// Read-only lifetime of the policy used at the dispatch gate.
@model
final class SandboxStatus {
  const SandboxStatus(this._readiness);

  final BehaviorSubject<SandboxReadiness> _readiness;

  SandboxReadiness? get current =>
      !_readiness.isClosed && _readiness.isLastEventValue
          ? _readiness.value
          : null;
}

/// Owns the process sandbox across a session: it provisions a confinement
/// once per policy and hands the same one to every command, so the
/// provisioning cost — on Windows a synchronous ACL tree-walk over the
/// workspace — is paid once rather than per launch.
@repository
class SandboxRepository {
  /// Confines through [guard], the host's mechanism. A host that
  /// [preparesHost] has one-time grants to check first and refuses to confine
  /// until it has been warmed up.
  SandboxRepository(
    SandboxBackend guard, {
    required SandboxTargets targets,
    bool preparesHost = false,
  }) : _targets = targets,
       _guard = guard {
    _logic = SandboxReadinessLogic(
      host: _ReadinessHost(this),
      preparesHost: preparesHost,
    );
    _binding = _logic.bind()..onOutput<ReadinessChanged>((_) => _publish());
    _logic.start();
    _readiness = BehaviorSubject.seeded(const SandboxDisabled());
  }

  final SandboxTargets _targets;
  final SandboxBackend _guard;
  late final SandboxReadinessLogic _logic;
  late final LogicBlockBinding<SandboxReadinessState> _binding;
  late final BehaviorSubject<SandboxReadiness> _readiness;

  _Entry? _entry;
  Future<PolicyChange>? _closing;
  SandboxPlan _plan = const SandboxOff();

  /// Where startup stands, as it moves.
  ValueStream<SandboxReadiness> get readiness => _readiness.stream;
  late final status = SandboxStatus(_readiness);

  /// What was decided about confinement for this session: off until a plan
  /// is adopted, then the policy every program runs under, as last widened.
  SandboxPlan get plan => _plan;

  int _revision = 0;

  /// Captures the active policy and the identity of the launch directory.
  CommandContext? commandContext(String directory) {
    final current = _plan;
    if (current is! SandboxPlanned ||
        _logic.value is! SandboxReadyState ||
        _logic.value.data.verified != current.spec ||
        _changes != null ||
        _closing != null ||
        hostFailure != null ||
        _blocked != null ||
        _validation == null ||
        _validation!.verify() != null) {
      return null;
    }
    final target = _targets.resolve(directory);
    if (target is! AccessTarget ||
        target.needsCreation ||
        !_targets.directory(target.path) ||
        !target.matches(_targets.resolve(current.spec.workspaceRoot))) {
      return null;
    }
    return CommandContext(current, target, _revision);
  }

  PolicyValidation? _validation;
  final _sessionReads = <String, AccessTarget>{};
  final _knownReads = <String, AccessTarget>{};
  final _session = <String, AccessTarget>{};
  final _known = <String, AccessTarget>{};
  Future<void>? _changes;
  String? _blocked;
  _Stage? _stage;
  final _declined = <AccessMode, Set<String>>{};

  /// The active policy remembers a refusal independently of the asking turn.
  void decline(AccessMode mode, String path) =>
      _declined.putIfAbsent(mode, () => <String>{}).add(path);

  /// Configuration notifications install the new launch barrier synchronously.
  SandboxPlan configure(SandboxPolicy? policy) {
    if (policy == null) {
      _validation = null;
      adopt(const SandboxOff());
      return _plan;
    }
    final validation = _validation = PolicyValidation(
      policy,
      _targets,
      _session.values,
      _known,
      _sessionReads,
      _knownReads,
    );
    final savedReads = policy.reads.map((read) => read.path).toSet();
    _knownReads
      ..removeWhere((path, _) => !savedReads.contains(path))
      ..addEntries(
        validation.reads.entries.where((e) => savedReads.contains(e.key)),
      );
    _known
      ..removeWhere((path, _) => !policy.saved.contains(path))
      ..addEntries(
        validation.grants.entries.where((e) => policy.saved.contains(e.key)),
      );
    final next = SandboxPlanned(
      spec: validation.spec,
    );
    final previous = _plan;
    _plan = next;
    if (validation.refusal case final reason?) {
      _blocked = reason;
      _logic.input(const WarmUp(null));
      _publish();
    } else if (_logic.value.data.candidate?.spec == next.spec &&
        _logic.value is SandboxReadyState) {
      _logic.value.data.verified = next.spec;
    } else if (previous is! SandboxPlanned ||
        previous.spec != next.spec ||
        _logic.value.data.spec != next.spec ||
        _blocked != null) {
      _logic.input(WarmUp(next.spec));
    } else {
      _publish();
    }
    return next;
  }

  AccessEvaluation evaluate(String raw, {AccessMode mode = AccessMode.write}) {
    final validation = _validation;
    if (validation == null) return AlreadyAllowed(raw);
    if (_logic.value is SandboxGatedState || _waitingOnHost) {
      return AccessDenied(raw, _logic.value.refusal);
    }
    if (_blocked case final reason?) return AccessDenied(raw, reason);
    final result = validation.evaluate(raw, mode);
    if (result is NeedsConsent &&
        _declined[mode]?.contains(result.target.path) == true) {
      return AccessDenied(result.target.path, 'denied by sandbox policy');
    }
    if (result is AlreadyAllowed &&
        _logic.value.data.verified != validation.spec) {
      return AccessDenied(result.path, 'the requested policy is not active');
    }
    return result;
  }

  /// Keeps other launches behind a barrier until the owner finalizes the
  /// provisional policy or restores the previously verified confinement.
  Future<GrantPreparation> prepareGrant(NeedsConsent request) async {
    final prior = _changes;
    final barrier = Completer<void>();
    _changes = barrier.future;
    await prior;
    await _logic.task;
    try {
      final current = _validation;
      if (current == null || _closing != null) return _stale;
      if (_logic.value is! SandboxReadyState || _blocked != null) {
        return PolicyRejected(_blocked ?? _logic.value.refusal);
      }
      final candidate = _prepare(current, request);
      if (candidate is PolicyChange) return candidate;
      candidate as GrantCandidate;
      _logic.value.data.candidate = candidate;
      _logic.input(WarmUp(candidate.spec));
      await _logic.task;
      _stage = _Stage(current, barrier);
      return candidate;
    } on Object catch (error) {
      _logic.value.data.candidate = null;
      _blocked = 'Unable to verify sandbox changes: $error';
      return PolicyRejected(_blocked!);
    } finally {
      if (_stage == null) _releaseBarrier(barrier);
    }
  }

  void _releaseBarrier(Completer<void> barrier) {
    if (identical(_changes, barrier.future)) _changes = null;
    barrier.complete();
  }

  static const _stale = PolicyRejected(
    'the request or sandbox changed, ask again',
  );

  GrantPreparation _prepare(PolicyValidation current, NeedsConsent request) {
    final evaluation = evaluate(request.target.source, mode: request.mode);
    if (evaluation is AlreadyAllowed) return const PolicyApplied();
    if (evaluation is! NeedsConsent ||
        !request.target.matches(evaluation.target)) {
      return _stale;
    }
    final target = request.mode == AccessMode.read
        ? _targets.resolve(request.target.source)
        : _targets.approve(request.target);
    if (target is TargetUnavailable) return PolicyRejected(target.reason);
    target as AccessTarget;
    if ((request.mode == AccessMode.write &&
            !_targets.directory(target.path)) ||
        (request.mode == AccessMode.read && !request.target.matches(target)) ||
        !target.matches(_targets.resolve(target.source))) {
      return _stale;
    }
    return GrantCandidate(current.spec, target, request.mode);
  }

  /// Rechecks the exact policy, host enforcement and approved path immediately
  /// before publication. No permission survives a change of identity.
  PolicyRejected? validateGrant(GrantCandidate candidate) {
    final current = _stage?.previous;
    final data = _logic.value.data;
    if (current == null ||
        !identical(data.candidate, candidate) ||
        !identical(current, _validation) ||
        _closing != null ||
        _declined[candidate.mode]?.contains(candidate.target.path) == true) {
      return _stale;
    }
    final target = candidate.target;
    final active = data.result;
    if (_logic.value is! SandboxReadyState || active is! SandboxAcquired) {
      return PolicyRejected(active?.failure ?? _logic.value.refusal);
    }
    final mode = candidate.mode;
    if (mode == AccessMode.read) {
      final report = active.enforcement;
      final paths = target.kind == TargetKind.file
          ? report.readableFiles
          : report.readableRoots;
      if (!report.enforced.contains(SandboxCapability.filesystemRead) ||
          !paths.contains(target.path)) {
        return const PolicyRejected('the requested read was not granted');
      }
    } else if (!active.enforcement.enforced.contains(
          SandboxCapability.filesystemWrite,
        ) ||
        !active.enforcement.writableRoots.contains(target.path)) {
      return const PolicyRejected('the requested directory was not granted');
    }
    if (!target.matches(_targets.resolve(target.source)) ||
        current.verify() != null) {
      return const PolicyRejected('the approved directory changed');
    }
    return null;
  }

  /// Consume the candidate exactly once. Rejected publication restores the
  /// verified policy before the next launch can acquire confinement.
  Future<PolicyChange> finishGrant(
    GrantCandidate candidate,
    PolicyChange publication,
  ) async {
    final data = _logic.value.data;
    final stage = _stage;
    if (stage == null || !identical(data.candidate, candidate)) return _stale;
    _stage = null;
    final current = stage.previous;
    try {
      if (publication is PolicyApplied) {
        if (current.policy.scope == GrantScope.session) {
          final target = candidate.target;
          (candidate.mode == AccessMode.read
                  ? _sessionReads
                  : _session)[target.path] =
              target;
          configure(current.policy);
        }
        if (data.verified == candidate.spec &&
            _validation?.spec == data.verified) {
          return publication;
        }
        _blocked = 'The published sandbox policy could not be verified';
        return PublicationUnknown(_blocked!);
      }
      data.candidate = null;
      if (identical(current, _validation) || _validation == null) {
        _logic.input(WarmUp(current.spec));
      }
      await _logic.task;
      if (publication is PublicationUnknown) {
        _blocked = publication.reason;
      } else if (_validation != null && _logic.value is! SandboxReadyState) {
        _blocked =
            'Unable to restore the previous sandbox: ${_logic.value.refusal}';
        return PolicyRejected(_blocked!);
      }
      return publication;
    } on Object catch (error) {
      _blocked = 'Unable to verify sandbox changes: $error';
      return PublicationUnknown(_blocked!);
    } finally {
      data.candidate = null;
      _releaseBarrier(stage.barrier);
    }
  }

  Future<PolicyChange> forget({AccessMode mode = AccessMode.write}) async {
    final current = _validation;
    if (current == null) return const PolicyRejected('the sandbox is off');
    final session = mode == AccessMode.read ? _sessionReads : _session;
    if (session.isNotEmpty || _changes != null) {
      session.clear();
      configure(current.policy);
    }
    final expected = _validation;
    await _changes;
    await _logic.task;
    if (!identical(expected, _validation) ||
        expected == null ||
        (mode == AccessMode.read
            ? expected.policy.reads.isNotEmpty
            : expected.policy.saved.isNotEmpty) ||
        _logic.value is! SandboxReadyState ||
        _logic.value.data.verified != expected.spec) {
      return PolicyRejected(_blocked ?? _logic.value.refusal);
    }
    _declined.remove(mode);
    return const PolicyApplied();
  }

  /// Low-level readiness entry point for isolated lifecycle tests.
  @visibleForTesting
  void adopt(SandboxPlan next) {
    final previous = _plan;
    _plan = next;
    if (next is SandboxOff) {
      _logic.input(const WarmUp(null));
      _publish();
    } else if (next is SandboxPlanned &&
        (previous is! SandboxPlanned || previous.spec != next.spec)) {
      _logic.input(WarmUp(next.spec));
    }
  }

  /// Whether the host can extend an already working setup.
  Future<bool> canAddParentAccess() async => false;

  /// Starts or retries one-time setup, then provisions the session.
  Future<void> initialize([SandboxSetup setup = SandboxSetup.standard]) {
    _revision++;
    _logic.input(Initialize(setup));
    return _logic.task;
  }

  void skipInitialization() => _logic.input(const SkipInitialization());

  /// Waits for changes, revalidates configured grants, then rebuilds.
  Future<PolicyChange> reset() async {
    _revision++;
    await _changes;
    await _logic.task;
    final current = _validation;
    if (current != null) {
      configure(current.policy);
      await _logic.task;
      if (_validation?.refusal case final reason?) {
        return PolicyRejected(reason);
      }
    }
    final data = _logic.value.data..resetResult = null;
    _logic.input(const Reset());
    await _logic.task;
    return data.resetResult ?? PolicyRejected(_logic.value.refusal);
  }

  /// Refuse launches if asynchronous host cleanup failed.
  @protected
  String? get hostFailure => null;

  /// The confinement for [spec], provisioned once and reused while the policy
  /// holds. Refuses with [SandboxInitializing] until the session has started.
  @visibleForTesting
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

  bool get _waitingOnHost =>
      _logic.value is SandboxWorkingState && _logic.value.data.preparesHost;

  /// Decides how a program should run under [plan]: confined by the sandbox
  /// provisioned for it, unconfined when the plan allows, or refused.
  Future<ConfinementDecision> confine() async {
    while (true) {
      if (_closing != null) {
        return const ConfinementRefused('the sandbox is closing');
      }
      if (_changes case final change?) {
        await change;
        continue;
      }
      // Initial setup can require user input. Once a policy has been verified,
      // queued launches can wait for its replacement and recheck it below.
      if (_plan is SandboxPlanned &&
          _waitingOnHost &&
          _logic.value.data.verified == null) {
        return ConfinementRefused(_logic.value.refusal);
      }
      final validation = _validation;
      if (validation != null) {
        if (validation.filesChanged) {
          configure(validation.policy);
          if (_validation!.filesChanged) {
            return const ConfinementRefused('read target is changing');
          }
          continue;
        }
        if (validation.verify() case final reason?) {
          return ConfinementRefused(reason);
        }
        await _logic.task;
        if (!identical(validation, _validation) || _changes != null) continue;
        if (hostFailure ?? _blocked case final reason?) {
          return ConfinementRefused(reason);
        }
      }
      final requested = _plan;
      final decision = await switch (requested) {
        SandboxOff() => Future.value(const Unconfined()),
        SandboxPlanned(:final spec) => _confineWith(spec),
      };
      if (identical(requested, _plan) && _changes == null && _closing == null) {
        if (_validation?.verify() case final reason?) {
          return ConfinementRefused(reason);
        }
        return decision;
      }
    }
  }

  Future<ConfinementDecision> _confineWith(SandboxSpec spec) async =>
      switch (_logic.value is SandboxFailedState &&
          _logic.value.data.result is! SandboxAcquired
      ? _logic.value.data.result ?? SandboxRefused(_logic.value.refusal)
      : await acquire(spec)) {
        SandboxAcquired(:final sandbox) => Confined(sandbox),
        SandboxInitializing() => ConfinementRefused(_logic.value.refusal),
        final failure => ConfinementRefused(
          failure.failure ?? _logic.value.refusal,
        ),
      };

  /// Releases the live confinement, if any, then the backend's own resources.
  /// Idempotent.
  Future<PolicyChange> dispose() => _closing ??= _dispose();

  Future<PolicyChange> _dispose() async {
    await _changes;
    await _logic.task;
    _binding.dispose();
    _logic.dispose();
    final entry = _entry;
    _entry = null;
    try {
      if (entry != null) await _release(entry);
      return await closeHost();
    } finally {
      await _guard.dispose().whenComplete(_readiness.close);
    }
  }

  /// Releases all owned host resources, including provisional changes.
  @protected
  Future<PolicyChange> closeHost() async => const PolicyApplied();

  /// Whether the host's one-time grants are already in place.
  @protected
  Future<bool> hostPrepared() async => true;

  /// Puts the host's one-time grants in place.
  @protected
  Future<HostPreparation> prepareHost(
    SandboxSpec spec,
    SandboxSetup setup,
  ) async => const HostPrepared();

  /// Reclaims what the host no longer needs, once the session's confinement
  /// is provisioned.
  @protected
  Future<PolicyChange> reclaimHost() async => const PolicyApplied();

  /// Reverses every grant the host holds and forgets every record of them.
  @protected
  Future<PolicyChange> resetHost() async => const PolicyApplied();

  /// Provisions a fresh confinement for [spec]. The extension point a
  /// platform-specialized repository overrides to drive its own grant
  /// lifecycle; the default simply asks the guard.
  @protected
  Future<SandboxAcquisition> provision(SandboxSpec spec) =>
      _guard.acquire(spec);

  Future<PolicyChange> _resetSession() async {
    final result = await resetHost();
    if (result is ResetBlocked) return result;
    final live = _entry;
    _entry = null;
    if (live != null) await _release(live);
    return result;
  }

  /// Recheck approved identities after waiting for exclusive host access.
  @protected
  String? verifyProvision(SandboxSpec spec) {
    final reason = _validation?.verify();
    if (reason != null) return reason;
    final candidate = _logic.value.data.candidate;
    if (candidate != null &&
        candidate.spec == spec &&
        !candidate.target.matches(
          _targets.resolve(candidate.target.source),
        )) {
      return 'the approved directory changed';
    }
    return null;
  }

  Future<SandboxAcquisition> _replace(_Entry? live, SandboxSpec spec) async {
    try {
      if (live != null) await _release(live);
      if (verifyProvision(spec) case final reason?) {
        return SandboxRefused(reason);
      }
      return await provision(spec);
    } on Object catch (error) {
      return SandboxRefused('provisioning failed: $error');
    }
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

  void _publish() {
    final validation = _validation;
    final data = _logic.value.data;
    final progress = validation != null && _logic.value is SandboxWorkingState
        ? _logic.value.progress
        : _logic.value.readiness;
    if (progress is SandboxReady &&
        data.candidate == null &&
        data.verified == validation?.spec &&
        _logic.value is SandboxReadyState) {
      _blocked = null;
    }
    if (progress is SandboxInitializationFailed && data.verified != null) {
      _blocked = progress.reason;
    }
    final readiness = _plan is SandboxOff
        ? const SandboxDisabled()
        : validation?.refusal != null
        ? SandboxInitializationFailed(validation!.refusal!)
        : progress is SandboxReady &&
              progress.notice == null &&
              validation?.notice != null
        ? SandboxReady(notice: validation!.notice)
        : progress;
    if (_readiness.isClosed || _readiness.value == readiness) return;
    _readiness.add(readiness);
  }
}

/// The repository as the readiness machine sees it.
class _ReadinessHost implements SandboxReadinessHost {
  _ReadinessHost(this._repository);

  final SandboxRepository _repository;

  @override
  Future<bool> hostPrepared() => _repository.hostPrepared();

  @override
  Future<HostPreparation> prepareHost(SandboxSpec spec, SandboxSetup setup) =>
      _repository.prepareHost(spec, setup);

  @override
  Future<SandboxAcquisition> provisionSession(SandboxSpec spec) =>
      _repository.acquire(spec);

  @override
  Future<PolicyChange> reclaimHost() => _repository.reclaimHost();

  @override
  Future<PolicyChange> resetSession() => _repository._resetSession();
}

final class _Stage {
  const _Stage(this.previous, this.barrier);
  final PolicyValidation previous;
  final Completer<void> barrier;
}

/// One provisioned (or provisioning) confinement, keyed by the policy that
/// asked for it, so a repeat request reuses it and a changed one evicts it.
class _Entry {
  _Entry(this.spec, this.acquisition);

  final SandboxSpec spec;
  final Future<SandboxAcquisition> acquisition;
}

@model
final class CommandContext {
  const CommandContext(this.plan, this.directory, this.revision);
  final SandboxPlanned plan;
  final AccessTarget directory;
  final int revision;

  bool matches(CommandContext? other) =>
      other != null &&
      identical(plan, other.plan) &&
      revision == other.revision &&
      directory.matches(other.directory);
}
