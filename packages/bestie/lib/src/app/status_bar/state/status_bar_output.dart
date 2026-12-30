import 'package:intentions/intentions.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

@model
sealed class StatusBarOutput {
  const StatusBarOutput();
}

@model
final class StatusBarStateUpdated extends StatusBarOutput {
  const StatusBarStateUpdated();
}

/// The balance is likely stale: the provider just came up or a turn just
/// spent something.
@model
final class RefreshCreditsRequested extends StatusBarOutput {
  const RefreshCreditsRequested();
}

/// The sandbox let go of [count] granted paths at the user's
/// request.
@model
final class SandboxForgotGrants extends StatusBarOutput {
  const SandboxForgotGrants(this.forgotten);

  final GrantsForgotten forgotten;
  int get count => forgotten.paths.length;
}

/// The sandbox finished its startup after the user had been shown the wait.
@model
final class SandboxBecameReady extends StatusBarOutput {
  const SandboxBecameReady([this.notice]);
  final String? notice;
}
