import 'package:intentions/intentions.dart';

/// Parent attributes require explicit consent for this setup attempt.
enum SandboxSetup { standard, withParentAccess }

/// Whether the host's one-time grants were put in place.
@model
sealed class HostPreparation {
  const HostPreparation();
}

/// Every grant is in place.
@model
final class HostPrepared extends HostPreparation {
  const HostPrepared();
}

/// A grant could not be put in place, for [reason].
@model
final class HostPreparationFailed extends HostPreparation {
  const HostPreparationFailed(this.reason);

  final String reason;
}
