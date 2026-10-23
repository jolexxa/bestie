import 'package:intentions/intentions.dart';

/// Outputs from the inspector logic block.
@model
sealed class InspectorOutput {
  const InspectorOutput();
}

/// An excerpt was activated: the chat should put its cursor on row
/// [itemIndex] and scroll there.
@model
final class JumpRequested extends InspectorOutput {
  const JumpRequested(this.itemIndex);

  final int itemIndex;
}
