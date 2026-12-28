import 'package:bestie_chat_view/src/state/models/write_access_choice.dart';
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// Mutable data container stored on the logic block blackboard.
///
/// Contains only UI-local state.
/// state lives on the embedded `SelectionLogic` child block.
@model
final class ChatData {
  /// Which answer to the ask for write access keyboard focus rests on.
  AccessRequest? pendingWriteAccess;
  WriteAccessChoice writeAccessChoice = WriteAccessChoice.deny;

  /// When an Escape last landed that a second one soon after would complete:
  /// into rewind when idle, into a cancel when a turn was interrupted.
  DateTime? escapeArmedAt;

  /// Where the cursor sat before rewind moved it, so cancelling can put it
  /// back.
  SelectionPosition? cursorBeforeRewind;
}
