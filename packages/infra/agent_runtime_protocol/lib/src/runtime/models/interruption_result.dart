import 'package:agent_runtime_protocol/src/runtime/models/agent_rejection_reason.dart';

/// Outcome of asking an agent to cut its current step short and pause at a
/// breakpoint.
sealed class InterruptionResult {
  const InterruptionResult();
}

final class InterruptionAccepted extends InterruptionResult {
  const InterruptionAccepted();
}

final class InterruptionRejected extends InterruptionResult {
  const InterruptionRejected({required this.reason, this.message});

  final AgentRuntimeRejectionReason reason;
  final String? message;
}
