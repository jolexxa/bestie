import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// One row of the Agents tray.
@model
sealed class ZoneAgent {
  const ZoneAgent();

  AgentSessionId get id;

  AgentName get name;
}

/// The primary agent, always the first row.
@model
final class PrimaryAgent extends ZoneAgent {
  const PrimaryAgent();

  @override
  AgentSessionId get id => primaryAgentSessionId;

  @override
  AgentName get name => primaryAgentName;
}

/// A subagent on the roster.
@model
final class SubagentAgent extends ZoneAgent {
  const SubagentAgent(this.summary);

  final SubagentSummary summary;

  @override
  AgentSessionId get id => summary.id;

  @override
  AgentName get name => summary.name;
}
