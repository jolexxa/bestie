import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:intentions/intentions.dart';

/// Inputs to the tool record logic block.
@model
sealed class ToolRecordInput {
  const ToolRecordInput();
}

/// The use case published what this call has to show of its record.
@model
final class RecordPublished extends ToolRecordInput {
  const RecordPublished(this.attachment);

  final ToolRecordAttachment attachment;
}
