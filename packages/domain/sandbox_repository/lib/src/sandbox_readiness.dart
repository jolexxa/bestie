import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'sandbox_readiness.mapper.dart';

/// How far the session's sandbox has come since startup.
@model
sealed class SandboxReadiness {
  const SandboxReadiness();
}

/// Startup has finished or paused for a user decision.
@model
sealed class SandboxSettled extends SandboxReadiness {
  const SandboxSettled();
}

/// Confinement is switched off. Programs may run unconfined.
@model
final class SandboxDisabled extends SandboxSettled {
  const SandboxDisabled();
}

/// The host needs one-time grants the user has to approve; nothing happens
/// until initialized.
@model
final class SandboxAwaitingInitialization extends SandboxSettled {
  const SandboxAwaitingInitialization();
}

/// The user deferred setup. Confinement is still required.
@model
final class SandboxInitializationSkipped extends SandboxSettled {
  const SandboxInitializationSkipped();
}

/// The host's one-time grants are being put in place.
@model
final class SandboxPreparingHost extends SandboxReadiness {
  const SandboxPreparingHost();
}

/// The host is prepared and the session's confinement is being provisioned.
@model
final class SandboxProvisioning extends SandboxReadiness {
  const SandboxProvisioning();
}

/// Startup work has settled: acquiring answers without waiting on it.
@model
final class SandboxReady extends SandboxSettled {
  const SandboxReady({this.notice});
  final String? notice;
}

/// Preparing the host failed for [reason]; the user may try again.
@model
@MappableClass()
final class SandboxInitializationFailed extends SandboxSettled
    with SandboxInitializationFailedMappable {
  const SandboxInitializationFailed(
    this.reason, {
    this.canRequestParentAccess = false,
  });

  final String reason;
  final bool canRequestParentAccess;
}
