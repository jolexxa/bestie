import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// Outcome of asking for a subagent.
@model
sealed class SubagentStartResult {
  const SubagentStartResult();
}

/// The subagent is running under [id]; its parent hears from it by message
/// once its run is over.
@model
final class SubagentStarted extends SubagentStartResult {
  const SubagentStarted(this.id, {String? assignmentId})
    : assignmentId = assignmentId ?? id;

  final String assignmentId;

  final AgentSessionId id;
}

/// No subagent started, for the [reason] given.
@model
final class SubagentRejected extends SubagentStartResult {
  const SubagentRejected(this.reason);

  final String reason;
}
