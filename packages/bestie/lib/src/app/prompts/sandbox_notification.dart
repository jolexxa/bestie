import 'package:agent_repository/agent_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

/// Sample the current readiness directly, even when the event stream lags.
@model
final class SandboxContext implements LiveContext {
  const SandboxContext(this._status);

  final SandboxStatus _status;

  @override
  String get text => switch (_status.current) {
    final status? => sandboxNotification(status),
    null => 'Sandbox status is unavailable.',
  };
}

/// Only describe the effect on tools. Host diagnostics can contain private
/// paths and text supplied by the workspace.
String sandboxNotification(SandboxReadiness readiness) => switch (readiness) {
  SandboxDisabled() =>
    'The process sandbox is disabled. Commands run without its protection.',
  SandboxAwaitingInitialization() =>
    'Sandboxed tools are unavailable while Bestie waits for the user to '
        'approve one-time sandbox setup.',
  SandboxInitializationSkipped() =>
    'The user skipped sandbox setup. Sandboxed tools are unavailable. '
        'Do not ask again unless the user requests it.',
  SandboxPreparingHost() || SandboxProvisioning() =>
    'Sandbox setup is in progress. Continue without sandboxed tools for '
        'now. Do not poll for readiness.',
  SandboxInitializationFailed() =>
    'Sandbox setup failed. Sandboxed tools may be unavailable. '
        'The user can retry setup in Bestie.',
  SandboxReady() =>
    'The process sandbox is ready. Sandboxed tools can run within their '
        'configured permissions.',
};
