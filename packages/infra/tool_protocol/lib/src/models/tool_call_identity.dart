import 'package:dart_mappable/dart_mappable.dart';
import 'package:meta/meta.dart';

part 'tool_call_identity.mapper.dart';

/// One dispatched call in a saved attempt. Provider wire IDs are separate.
@immutable
@MappableClass()
final class ToolCallIdentity with ToolCallIdentityMappable {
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
}

enum ToolOutputKind {
  shell,
  text;

  static ToolOutputKind fromTool(String toolName) =>
      toolName == 'bash' ? shell : text;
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

  ToolOutputKind get kind => ToolOutputKind.fromTool(toolName);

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
  /// Resolve a full public ID in this agent and session for [kind].
  /// Model reads also record missing or hidden matches as observations.
  ToolOutput? lookup(
    String agentId,
    String callId, {
    ToolCallIdentity? reader,
    ToolOutputKind? kind,
  });

  /// Starts with the current permission and publishes changes and revocation.
  Stream<ToolOutput?> watch(String agentId, String callId);

  /// Readable records in descending settlement order.
  Iterable<ToolOutput> get newest;
}
