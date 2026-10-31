import 'package:agent_repository/src/agent/follow_up_queue.dart';
import 'package:intentions/intentions.dart';

/// What cutting the history back to just before one user message would take
/// with it, as the history stands right now.
@model
final class RewindPreview {
  const RewindPreview({
    required this.entryId,
    required this.message,
    required this.toolCallIds,
    required this.followUps,
  });

  final String entryId;

  /// The message's text, handed back for editing once the cut is made.
  final String message;

  /// Calls the cut removes, whose work is no longer wanted.
  final List<String> toolCallIds;

  /// Follow-ups the cut removes; those from calls it keeps go back in the
  /// queue.
  final List<FollowUp> followUps;
}

/// Outcome of cutting the primary session's history back to just before one
/// of the user's messages.
@model
sealed class RewindResult {
  const RewindResult();
}

/// The history now ends just before the message, whose text is handed back
/// so it can be edited and sent again.
@model
final class Rewound extends RewindResult {
  const Rewound({required this.message});

  final String message;
}

/// No user message that opened a turn carries that id.
@model
final class RewindTargetNotFound extends RewindResult {
  const RewindTargetNotFound();
}
