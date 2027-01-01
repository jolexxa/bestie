import 'package:conversation_protocol/src/agent_name.dart';
import 'package:conversation_protocol/src/agent_session_id.dart';
import 'package:intentions/intentions.dart';

/// Public lifecycle states, independent of activity within a turn.
@model
sealed class SubagentStatus {}

@model
enum WorkerStatus implements SubagentStatus { running, completed, failed }

@model
enum VoiceStatus implements SubagentStatus { active, ending, ended }

/// A roster row. Each kind of participant owns its lifecycle.
@model
sealed class SubagentSummary {
  const SubagentSummary({required this.id, required this.name, this.headline});

  final AgentSessionId id;
  final AgentName name;
  final String? headline;
  SubagentStatus get status;
}

@model
final class WorkerSummary extends SubagentSummary {
  const WorkerSummary({
    required super.id,
    required super.name,
    required this.status,
    super.headline,
    String? assignmentId,
  }) : assignmentId = assignmentId ?? id;

  final String assignmentId;

  @override
  final WorkerStatus status;
}

@model
final class VoiceSummary extends SubagentSummary {
  const VoiceSummary({
    required super.id,
    required this.callNumber,
    required this.status,
    super.headline,
  }) : super(name: voiceAgentName);

  /// Stable within the conversation, even after earlier calls are dismissed.
  final int callNumber;

  @override
  final VoiceStatus status;
}
