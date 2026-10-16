import 'package:intentions/intentions.dart';

/// Outputs produced by the tool record logic block.
@model
sealed class ToolRecordOutput {
  const ToolRecordOutput();
}

/// What there is to draw of the record changed — rebuild around it.
@model
final class RecordChanged extends ToolRecordOutput {
  const RecordChanged();
}
