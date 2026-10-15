import 'package:bestie_chat_view/src/state/models/write_access_choice.dart';
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:intentions/intentions.dart';

/// The reasoning mode every model offers: think however the provider
/// configures it.
const String reasoningAuto = 'auto';

/// The reasoning mode that asks the model not to think.
const String reasoningOff = 'off';

/// Mutable data container stored on the logic block blackboard.
///
/// Contains only UI-local state.
/// state lives on the embedded `SelectionLogic` child block.
@model
final class ChatData {
  /// Current reasoning mode string (e.g. 'auto', 'off', 'low').
  String reasoningMode = reasoningAuto;

  /// Which answer to the ask for write access keyboard focus rests on.
  WriteAccessChoice writeAccessChoice = WriteAccessChoice.deny;

  /// When a bare Escape last landed with nothing to stop. A second one soon
  /// after completes the chord that enters rewind.
  DateTime? escapeArmedAt;

  /// Where the cursor sat before rewind moved it, so cancelling can put it
  /// back.
  SelectionPosition? cursorBeforeRewind;
}
