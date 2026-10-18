import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// What a one-line activity row says at its trailing edge.
@model
sealed class RowFact {
  const RowFact();

  /// The fact [item] carries, or null when there is nothing worth saying.
  /// A running row offers to stop the turn while [stoppable].
  static RowFact? fromTimelineItem(
    TimelineItem item, {
    required bool stoppable,
  }) => switch (item) {
    ActivityStubTimelineItem(running: true) ||
    ToolCallDraftTimelineItem() => stoppable ? const StopHint() : null,
    ToolActivityTimelineItem(:final result) => result?.contribution?.fact,
    BackgroundJobTimelineItem(:final settled) => settled?.contribution?.fact,
    JobReportTimelineItem(:final report) => report.contribution?.fact,
    _ => null,
  };
}

/// A process that ended any way but cleanly.
@model
final class ExitFact extends RowFact {
  const ExitFact(this.status);

  final ExitStatus status;
}

/// Lines a call [added] to a file and, for an edit, the lines it [removed].
@model
final class ChangeFact extends RowFact {
  const ChangeFact(this.added, [this.removed]);

  final int added;
  final int? removed;

  /// `+2 −1`, or `+12` for a new file.
  String get text => switch (removed) {
    final removed? => '+$added −$removed',
    null => '+$added',
  };
}

/// `Esc Stop` on the running row.
@model
final class StopHint extends RowFact {
  const StopHint();
}

/// How a process ended, as a row or the inspector says it.
extension ExitStatusText on ExitStatus {
  String get text => switch (this) {
    ExitedWithCode(:final code) => 'exit $code',
    KilledBySignal(:final signal) => 'signal $signal',
    ExitUnreported() => 'exit ?',
  };
}

/// What a call's contribution says on its row.
extension ContributionFact on Contribution {
  /// The fact worth a row's trailing edge, or null when there is none.
  RowFact? get fact => switch (this) {
    ExitContribution(status: ExitedWithCode(code: 0)) => null,
    ExitContribution(:final status) => ExitFact(status),
    DiffContribution(:final added, :final removed) => ChangeFact(
      added,
      removed,
    ),
    CreatedFileContribution(:final lines) => ChangeFact(lines),
    _ => null,
  };
}
