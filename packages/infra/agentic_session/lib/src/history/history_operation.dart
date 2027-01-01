import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:tool_protocol/tool_protocol.dart'
    show ToolCallIdentityMapper, ToolCallResponseMapper;

part 'history_operation.mapper.dart';

const int _codec = GenerateMethods.decode | GenerateMethods.encode;

@MappableEnum()
enum HistoryOutcome { completed, failed, stopped, interrupted, stopping }

/// A placement in an agent's tree. A reply without evidence is interrupted.
@MappableClass(generateMethods: _codec)
final class HistoryEntry with HistoryEntryMappable {
  const HistoryEntry({
    required this.id,
    required this.parentId,
    this.callId,
    this.evidenceId,
  });

  final String id;
  final String? parentId;
  final String? callId;
  final String? evidenceId;
}

@MappableClass(generateMethods: _codec)
final class Admission with AdmissionMappable {
  Admission({
    required this.preRevisionId,
    this.userEntryId,
    Set<String> consumed = const {},
  }) : consumed = Set.unmodifiable(consumed);

  final String preRevisionId;
  final String? userEntryId;
  final Set<String> consumed;
}

/// Commit order alone does not imply a causal dependency.
@MappableClass(discriminatorKey: 'kind', generateMethods: _codec)
sealed class HistoryOperation with HistoryOperationMappable {
  HistoryOperation({
    required this.id,
    required this.agentId,
    Set<String> dependencies = const {},
  }) : dependencies = Set.unmodifiable(dependencies);

  final String id;
  final String agentId;

  /// Exact operations observed, including witnesses of negative lookups.
  final Set<String> dependencies;

  Iterable<String> get references;
}

/// Only these operations advance an agent's selected position. A new position
/// can seal entries, join replies, or record a transition without any entry.
@MappableClass(discriminatorValue: 'position', generateMethods: _codec)
final class PositionChanged extends HistoryOperation
    with PositionChangedMappable {
  PositionChanged({
    required super.id,
    required super.agentId,
    required this.previousId,
    this.admission,
    this.assignmentId,
    this.responseId,
    this.outcome,
    List<HistoryEntry> entries = const [],
    List<String> calls = const [],
    super.dependencies,
  }) : entries = List.unmodifiable(entries),
       calls = List.unmodifiable(calls);

  final String? previousId;
  final Admission? admission;
  final String? assignmentId;
  final String? responseId;
  final HistoryOutcome? outcome;
  final List<HistoryEntry> entries;

  /// Public call IDs in dispatch order on the sealed assistant step.
  final List<String> calls;

  @override
  Iterable<String> get references sync* {
    yield* dependencies;
    if (previousId case final previous?) yield previous;
    if (admission case final input?) yield* input.consumed;
    for (final entry in entries) {
      if (entry.evidenceId case final evidence?) yield evidence;
    }
  }
}

/// A model-facing result or handoff. Independent of its siblings and of
/// placement in a transcript. Artifacts remain bounded by the observed extent.
@MappableClass(discriminatorValue: 'evidence', generateMethods: _codec)
final class CallEvidence extends HistoryOperation with CallEvidenceMappable {
  CallEvidence({
    required super.id,
    required super.agentId,
    required this.stepId,
    required this.response,
    this.artifact,
    this.readableBytes,
    super.dependencies,
  });

  final String stepId;
  final ToolCallResponse response;
  String get callId => response.callId;
  final String? artifact;
  final int? readableBytes;
  bool get handoff => response is ToolCallInBackground;

  @override
  Iterable<String> get references => [stepId, ...dependencies];
}

/// Arrival does not advance the recipient. Only admission consumes a delivery.
@MappableClass(generateMethods: _codec)
sealed class Delivery extends HistoryOperation with DeliveryMappable {
  Delivery({
    required super.id,
    required super.agentId,
    required this.producerId,
    required this.recipientId,
    super.dependencies,
  });

  final String producerId;
  final String recipientId;

  /// A verified report supersedes an observation of the same handoff.
  /// Messages each arrive independently, even from the same producer.
  String get slotId => switch (this) {
    ReportDelivery() => producerId,
    MessageDelivery() => id,
  };

  @override
  Iterable<String> get references => [producerId, ...dependencies];
}

/// The first delivery establishes both the worker and the delegation.
@MappableClass(generateMethods: _codec)
final class WorkerAssignment with WorkerAssignmentMappable {
  const WorkerAssignment({required this.id, required this.name});
  final String id;
  final String name;
}

@MappableClass(discriminatorValue: 'message', generateMethods: _codec)
final class MessageDelivery extends Delivery with MessageDeliveryMappable {
  MessageDelivery({
    required super.id,
    required super.agentId,
    required super.producerId,
    required super.recipientId,
    required this.message,
    this.opens,
    this.targetAssignmentId,
    super.dependencies,
  });
  final AgentMessage message;
  final WorkerAssignment? opens;
  final String? targetAssignmentId;
}

@MappableClass(discriminatorValue: 'report', generateMethods: _codec)
final class ReportDelivery extends Delivery with ReportDeliveryMappable {
  ReportDelivery({
    required super.id,
    required super.agentId,
    required super.producerId,
    required super.recipientId,
    required this.report,
    super.dependencies,
  });
  final DeliveredJobReport report;
}

/// Records cancellation without replacing the open step. Pending tools
/// can still settle against their original IDs.
@MappableClass(discriminatorValue: 'stop', generateMethods: _codec)
final class AssignmentStop extends HistoryOperation
    with AssignmentStopMappable {
  AssignmentStop({
    required super.id,
    required super.agentId,
    required this.assignmentId,
    required super.dependencies,
    this.caller,
  });

  final String assignmentId;
  final ToolCallIdentity? caller;

  @override
  Iterable<String> get references => dependencies;
}

/// A separately observed effect such as a dispatch, receipt or interaction.
@MappableClass(discriminatorValue: 'effect', generateMethods: _codec)
final class HistoryEffect extends HistoryOperation with HistoryEffectMappable {
  HistoryEffect({
    required super.id,
    required super.agentId,
    required this.originId,
    super.dependencies,
  });

  final String originId;

  @override
  Iterable<String> get references => [originId, ...dependencies];
}
