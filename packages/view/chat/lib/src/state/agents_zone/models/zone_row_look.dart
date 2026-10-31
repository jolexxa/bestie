import 'package:intentions/intentions.dart';

/// How a zone row is drawn.
@model
enum ZoneRowLook {
  /// Plain.
  rest,

  /// Filled: the agent whose jobs have focus.
  highlighted,

  /// Filled and marked with the focus bar.
  focused,
}
