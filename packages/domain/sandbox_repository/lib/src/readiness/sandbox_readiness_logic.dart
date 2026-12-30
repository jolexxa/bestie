import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/host_preparation.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_data.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_host.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_input.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_output.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_readiness.dart';
import 'package:sandbox_repository/src/sandbox_repository.dart';

// ── Base state ──────────────────────────────────────────────

/// Where the session's sandbox stands since startup.
@model
sealed class SandboxReadinessState extends StateLogic<SandboxReadinessState> {
  SandboxReadinessData get data => get<SandboxReadinessData>();

  SandboxReadinessHost get host => data.host;

  /// The policy the session was warmed for; only read by states [WarmUp]
  /// leads to.
  SandboxSpec get spec => data.spec!;

  /// How this reads to the rest of the app. A host with no one-time work is
  /// ready throughout: nothing it does on the way needs the user.
  SandboxReadiness get readiness =>
      data.preparesHost ? progress : const SandboxReady();

  /// Where startup stands for a host that prepares.
  SandboxReadiness get progress;

  /// Whether a confinement may be acquired right now.
  bool get acceptsAcquire => false;

  /// Why a program is refused while [acceptsAcquire] is false.
  String get refusal =>
      'The sandbox is still being initialized. Try again once it is ready.';

  Transition warm(WarmUp input) {
    data.setupNotice = null;
    data.spec = input.spec;
    data.result = null;
    return input.spec == null
        ? to<SandboxDormantState>()
        : to<SandboxCheckingHostState>();
  }

  Transition fail(String reason) {
    data.failure = reason;
    return to<SandboxFailedState>();
  }

  static HostWorkFailed unexpected(Object error) => HostWorkFailed('$error');
}

// ── Compound states ─────────────────────────────────────────

/// Nothing is in flight: the session can be warmed up or reset.
@model
sealed class SandboxRestingState extends SandboxReadinessState {
  SandboxRestingState() {
    on<WarmUp>(warm);
    on<Reset>((_) => to<SandboxResettingState>());
  }
}

/// The user can start or retry initialization.
@model
sealed class SandboxGatedState extends SandboxRestingState {
  SandboxGatedState() {
    on<Initialize>((input) {
      data.setup = input.setup;
      return to<SandboxPreparingHostState>();
    });
  }

  @override
  SandboxReadiness get readiness => progress;
}

/// Host operations must finish in order. A newer request supersedes the
/// result of the current step before another step can start.
@model
sealed class SandboxWorkingState extends SandboxReadinessState {
  SandboxWorkingState() {
    on<WarmUp>((request) {
      data.pending = request;
      output(const ReadinessChanged());
      return toSelf();
    });
  }

  Transition settle(Transition Function() next) {
    final pending = data.pending;
    if (pending == null) return next();
    data.pending = null;
    input(pending);
    return to<SandboxDormantState>();
  }
}

/// The host is busy with a step of its own; nothing may be acquired.
@model
sealed class SandboxHostWorkingState extends SandboxWorkingState {
  SandboxHostWorkingState() {
    on<HostWorkFailed>((input) => settle(() => fail(input.reason)));
  }

  @override
  SandboxReadiness get progress => const SandboxPreparingHost();
}

// ── Concrete states ─────────────────────────────────────────

/// Nothing has been asked yet. A host with grants to check refuses until it
/// is warmed up; any other is ready as it stands.
@model
final class SandboxDormantState extends SandboxRestingState {
  SandboxDormantState() {
    onEnter(() => output(const ReadinessChanged()));
  }

  @override
  SandboxReadiness get progress => const SandboxPreparingHost();

  @override
  bool get acceptsAcquire => !data.preparesHost;
}

/// Asking the host whether its one-time grants are in place.
@model
final class SandboxCheckingHostState extends SandboxHostWorkingState {
  SandboxCheckingHostState() {
    onEnter(() {
      output(const ReadinessChanged());
      async(host.hostPrepared())
          .input((prepared) => HostChecked(prepared: prepared))
          .errorInput(SandboxReadinessState.unexpected);
    });

    on<HostChecked>(
      (input) => settle(
        () => input.prepared
            ? to<SandboxProvisioningState>()
            : to<SandboxAwaitingState>(),
      ),
    );
  }

  @override
  bool get acceptsAcquire => !data.preparesHost;
}

/// The host needs its one-time grants and the user has not asked for them.
@model
final class SandboxAwaitingState extends SandboxGatedState {
  SandboxAwaitingState() {
    onEnter(() => output(const ReadinessChanged()));
    on<SkipInitialization>((_) => to<SandboxSkippedState>());
  }

  @override
  SandboxReadiness get progress => const SandboxAwaitingInitialization();

  @override
  String get refusal =>
      'The sandbox requires one-time initialization before use.';
}

/// Policy edits still apply when setup resumes.
@model
final class SandboxSkippedState extends SandboxGatedState {
  SandboxSkippedState() {
    onEnter(() => output(const ReadinessChanged()));
  }

  @override
  Transition warm(WarmUp input) {
    if (input.spec == null) return super.warm(input);
    data.setupNotice = null;
    data.spec = input.spec;
    return toSelf();
  }

  @override
  SandboxReadiness get progress => const SandboxInitializationSkipped();

  @override
  String get refusal => 'Sandbox setup was skipped. Initialize it before use.';
}

/// The host's one-time grants are being put in place.
@model
final class SandboxPreparingHostState extends SandboxHostWorkingState {
  SandboxPreparingHostState() {
    onEnter(() {
      output(const ReadinessChanged());
      async(host.prepareHost(spec, data.setup))
          .input(HostPreparationSettled.new)
          .errorInput(SandboxReadinessState.unexpected);
    });

    on<HostPreparationSettled>(
      (input) => settle(
        () => switch (input.preparation) {
          HostPrepared() => _prepared(),
          HostPreparationFailed(:final reason) when data.verified == spec =>
            _retained(reason),
          HostPreparationFailed(:final reason) => fail(reason),
        },
      ),
    );
  }

  Transition _prepared() {
    data.setupNotice = data.verified == spec
        ? 'Windows parent access enabled.'
        : null;
    return to<SandboxProvisioningState>();
  }

  Transition _retained(String reason) {
    data.setupNotice = reason;
    return to<SandboxReadyState>();
  }
}

/// The session's confinement is being provisioned; acquiring joins it.
@model
final class SandboxProvisioningState extends SandboxWorkingState {
  SandboxProvisioningState() {
    onEnter(() {
      output(const ReadinessChanged());
      async(host.provisionSession(spec))
          .input(SessionProvisioned.new)
          .errorInput(SandboxReadinessState.unexpected);
    });

    on<HostWorkFailed>((error) => settle(() => fail(error.reason)));
    on<SessionProvisioned>(
      (event) => settle(() {
        data.result = event.result;
        final failure = event.result.failure;
        if (failure != null) return fail(failure);
        return to<SandboxReclaimingState>();
      }),
    );
  }

  @override
  SandboxReadiness get progress => const SandboxProvisioning();

  @override
  bool get acceptsAcquire => !data.preparesHost || data.pending == null;
}

@model
final class SandboxReclaimingState extends SandboxWorkingState {
  SandboxReclaimingState() {
    onEnter(() {
      async(
        host.reclaimHost(),
      ).input(HostReclaimed.new).errorInput(SandboxReadinessState.unexpected);
    });
    on<HostReclaimed>(
      (event) => settle(() {
        if (event.result case PolicyRejected(:final reason)) {
          return fail(reason);
        }
        if (data.candidate?.spec != spec) data.verified = spec;
        return to<SandboxReadyState>();
      }),
    );
    on<HostWorkFailed>((error) => settle(() => fail(error.reason)));
  }

  @override
  SandboxReadiness get progress => const SandboxProvisioning();

  @override
  bool get acceptsAcquire => data.pending == null;
}

/// All host work has settled.
@model
final class SandboxReadyState extends SandboxRestingState {
  SandboxReadyState() {
    on<Initialize>((input) {
      if (input.setup != SandboxSetup.withParentAccess || !data.preparesHost) {
        return toSelf();
      }
      data.setup = input.setup;
      return to<SandboxPreparingHostState>();
    });
    onEnter(() {
      output(const ReadinessChanged());
    });
  }

  @override
  SandboxReadiness get progress => data.setupNotice == null
      ? const SandboxReady()
      : SandboxReady(notice: data.setupNotice);

  @override
  bool get acceptsAcquire => true;
}

/// Initialization failed; the user may try again or reset.
@model
final class SandboxFailedState extends SandboxGatedState {
  SandboxFailedState() {
    onEnter(() => output(const ReadinessChanged()));
  }

  @override
  SandboxReadiness get progress => SandboxInitializationFailed(
    data.failure,
    canRequestParentAccess: data.preparesHost && data.verified == null,
  );

  @override
  String get refusal =>
      'Sandbox initialization failed: ${data.failure}. Resolve the failure '
      'and try again.';
}

/// Every grant is being reversed; the session starts over once it is done.
@model
final class SandboxResettingState extends SandboxHostWorkingState {
  SandboxResettingState() {
    onEnter(() {
      output(const ReadinessChanged());
      async(
        host.resetSession(),
      ).input(HostReset.new).errorInput(SandboxReadinessState.unexpected);
    });

    on<HostReset>((event) {
      data.resetResult = event.result;
      if (event.result is PolicyApplied) data.verified = null;
      return settle(
        () => switch (event.result) {
          ResetBlocked() || PolicyApplied() =>
            data.spec == null
                ? to<SandboxDormantState>()
                : to<SandboxCheckingHostState>(),
          PolicyRejected(:final reason) => fail(reason),
        },
      );
    });
  }
}

// ── Logic block ─────────────────────────────────────────────

/// The state machine behind a [SandboxRepository]'s readiness.
@PartOf(SandboxRepository)
final class SandboxReadinessLogic extends LogicBlock<SandboxReadinessState> {
  SandboxReadinessLogic({
    required SandboxReadinessHost host,
    required bool preparesHost,
  }) {
    set(SandboxReadinessData(host: host, preparesHost: preparesHost));

    set(SandboxDormantState());
    set(SandboxCheckingHostState());
    set(SandboxAwaitingState());
    set(SandboxSkippedState());
    set(SandboxPreparingHostState());
    set(SandboxProvisioningState());
    set(SandboxReadyState());
    set(SandboxReclaimingState());
    set(SandboxFailedState());
    set(SandboxResettingState());
  }

  @override
  Transition getInitialState() => to<SandboxDormantState>();
}

extension AcquisitionFailure on SandboxAcquisition {
  String? get failure => switch (this) {
    SandboxAcquired() => null,
    SandboxInitializing() => 'the sandbox is still initializing',
    SandboxRefused(:final reason) ||
    SandboxUnavailable(:final reason) => reason,
    SandboxConsentDeclined(:final path) => 'consent declined for $path',
    SandboxProvisioningFailed(:final operation, :final reason) =>
      '$operation: $reason',
  };
}
