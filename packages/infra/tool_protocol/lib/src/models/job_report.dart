import 'package:tool_protocol/src/models/job.dart';
import 'package:tool_protocol/src/models/tool_call_identity.dart';

/// A background job's settled outcome, addressed to the agent that started it.
final class JobReport {
  const JobReport({
    required this.identity,
    required this.toolName,
    required this.arguments,
    required this.outcome,
    this.readableBytes,
  });

  final ToolCallIdentity identity;
  String get conversationId => identity.conversationId;
  String get agentId => identity.agentId;
  String get callId => identity.callId;
  final String toolName;

  /// The originating call's arguments, so a consumer can label the report.
  final Map<String, Object?> arguments;

  final JobOutcome outcome;
  final int? readableBytes;
}
