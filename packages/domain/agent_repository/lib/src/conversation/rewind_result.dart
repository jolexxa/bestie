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

/// Work that would stop if this particular cut were made.
@model
final class RewindConfirmation extends RewindResult {
  const RewindConfirmation({
    required this.entryId,
    required this.conversationId,
    this.workers = const {},
    this.jobs = const {},
  });

  final String entryId;
  final String conversationId;
  final Set<String> workers;
  final Map<String, Set<String>> jobs;

  int get jobCount => jobs.values.fold(0, (total, ids) => total + ids.length);

  bool get stopsWork => workers.isNotEmpty || jobs.isNotEmpty;

  /// Finishing work needs no second warning. New work does.
  bool covers(RewindConfirmation current) =>
      entryId == current.entryId &&
      conversationId == current.conversationId &&
      workers.containsAll(current.workers) &&
      current.jobs.entries.every(
        (entry) => jobs[entry.key]?.containsAll(entry.value) ?? false,
      );
}

/// The primary is no longer ready to rewind.
@model
final class RewindUnavailable extends RewindResult {
  const RewindUnavailable();
}
