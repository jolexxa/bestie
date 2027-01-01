import 'package:meta/meta.dart';

/// One dispatched call in a saved attempt. Provider wire IDs are separate.
@immutable
final class ToolCallIdentity {
  const ToolCallIdentity({
    required this.conversationId,
    required this.agentId,
    required this.responseId,
    required this.callId,
  });

  final String conversationId;
  final String agentId;
  final String responseId;
  final String callId;

  @override
  bool operator ==(Object other) =>
      other is ToolCallIdentity &&
      other.conversationId == conversationId &&
      other.agentId == agentId &&
      other.responseId == responseId &&
      other.callId == callId;

  @override
  int get hashCode => Object.hash(conversationId, agentId, responseId, callId);
}

/// A selected artifact or an authorized live registration.
@immutable
final class ToolOutput {
  const ToolOutput({
    required this.identity,
    required this.toolName,
    required this.evidenceId,
    required this.readableBytes,
  });

  final ToolCallIdentity identity;
  final String toolName;
  final String evidenceId;

  /// The immutable prefix available to a reader. Null denotes live access.
  final int? readableBytes;

  @override
  bool operator ==(Object other) =>
      other is ToolOutput &&
      other.identity == identity &&
      other.toolName == toolName &&
      other.evidenceId == evidenceId &&
      other.readableBytes == readableBytes;

  @override
  int get hashCode =>
      Object.hash(identity, toolName, evidenceId, readableBytes);
}

/// Output authority bound to one open instance of a saved session.
abstract interface class ToolOutputAccess {
  /// Resolve a full public ID. Model reads also record the observation,
  /// including a missing or hidden match, for the calling attempt.
  ToolOutput? lookup(
    String agentId,
    String callId, {
    ToolCallIdentity? reader,
  });

  /// Starts with the current permission and publishes changes and revocation.
  Stream<ToolOutput?> watch(String agentId, String callId);

  /// Readable records in descending settlement order.
  Iterable<ToolOutput> get newest;
}
