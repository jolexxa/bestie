import 'package:agent_runtime_protocol/src/agent.dart';
import 'package:agent_runtime_protocol/src/runtime/models/agent_rejection_reason.dart';

/// Outcome of creating a subagent.
sealed class StartSubagentResult {
  const StartSubagentResult();
}

final class StartSubagentStarted extends StartSubagentResult {
  const StartSubagentStarted(this.agent);

  final Agent agent;
}

final class StartSubagentRejected extends StartSubagentResult {
  const StartSubagentRejected({
    required this.reason,
    this.message,
    this.pendingRelease,
  });

  final AgentRuntimeRejectionReason reason;
  final String? message;

  /// A possibly opened allocation that can only be released.
  final Agent? pendingRelease;
}
