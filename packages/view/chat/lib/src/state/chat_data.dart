import 'package:bestie_chat_view/src/state/models/write_access_choice.dart';
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:intentions/intentions.dart';

/// Mutable data container stored on the logic block blackboard.
///
/// Contains only UI-local state.
/// state lives on the embedded `SelectionLogic` child block.
@model
final class ChatData {
  /// Which answer to the ask for write access keyboard focus rests on.
  WriteAccessChoice writeAccessChoice = WriteAccessChoice.deny;

  /// When a bare Escape last landed with nothing to stop. A second one soon
  /// after completes the chord that enters rewind.
  DateTime? escapeArmedAt;

  /// Where the cursor sat before rewind moved it, so cancelling can put it
  /// back.
  SelectionPosition? cursorBeforeRewind;
}
