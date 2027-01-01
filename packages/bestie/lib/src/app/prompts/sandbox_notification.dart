import 'package:agent_repository/agent_repository.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

/// A new binding starts with the current readiness. Losing the source
/// replaces its last observation without exposing host diagnostics.
Stream<ModelContextUpdate> sandboxContext(
  ValueStream<SandboxReadiness> readiness,
) {
  var version = 0;
  return readiness
      .materialize()
      .map(
        (event) => switch (event) {
          DataNotification(:final value) => sandboxNotification(value),
          _ => 'Sandbox status is unavailable.',
        },
      )
      .distinct()
      .map((text) => ModelContextUpdate('sandbox', ++version, text));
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
