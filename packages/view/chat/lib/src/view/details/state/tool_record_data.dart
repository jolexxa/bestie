import 'package:intentions/intentions.dart';

/// Shared mutable data stored on the tool record blackboard.
@model
class ToolRecordData {
  ToolRecordData({required this.toolCallId, required this.agentId});

  /// The call whose record this follows.
  final String toolCallId;

  /// The agent that made the call.
  final String agentId;

  /// The record's text once it is in memory, or null while it is not.
  String? text;

  /// How much of the record is being read, as it sits on disk, or null while
  /// none is.
  int? reading;
}
