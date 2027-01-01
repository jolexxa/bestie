import 'package:bestie_chat_view/src/state/models/approval_choice.dart';
import 'package:bestie_chat_view/src/state/selection/selection_position.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

@model
final class ChatData {
  ChatData({required this.viewed, this.draft});

  AgentSnapshot viewed;
  ComposerDraft? draft;
  int? submittedDraftRevision;

  /// Which answer to the permission request keyboard focus rests on.
  ApprovalRequest? pendingApproval;
  ApprovalChoice approvalChoice = ApprovalChoice.deny;

  /// When an Escape last landed that a second one soon after would complete:
  /// into rewind when idle, into a cancel when a turn was interrupted.
  DateTime? escapeArmedAt;

  /// Where the cursor sat before rewind moved it, so cancelling can put it
  /// back.
  SelectionPosition? cursorBeforeRewind;
}
