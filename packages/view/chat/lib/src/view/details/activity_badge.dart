import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// The glyph and accent a timeline row wears for its status, derived once so
/// the chat stub and the details header you open cannot disagree.
@model
final class ActivityBadge {
  const ActivityBadge({required this.glyph, required this.accent});

  /// ✓ for work that went well, ✗ for work that did not.
  factory ActivityBadge.outcome({required bool succeeded}) => succeeded
      ? const ActivityBadge(glyph: '✓', accent: DetailAccent.success)
      : const ActivityBadge(glyph: '✗', accent: DetailAccent.error);

  final String glyph;
  final DetailAccent accent;

  /// The badge for [item], or null for rows that carry no status of their
  /// own — plain messages, notices, model cards.
  static ActivityBadge? fromTimelineItem(TimelineItem item) => switch (item) {
    ActivityStubTimelineItem(running: true) => const ActivityBadge(
      glyph: '·',
      accent: DetailAccent.running,
    ),
    BackgroundJobTimelineItem(settled: null) => const ActivityBadge(
      glyph: '●',
      accent: DetailAccent.running,
    ),
    BackgroundJobTimelineItem(:final settled) => ActivityBadge.outcome(
      succeeded: settled!.succeeded,
    ),
    JobReportTimelineItem(:final report) => ActivityBadge.outcome(
      succeeded: report.succeeded,
    ),
    AgentMessageTimelineItem(:final message) => fromAgentMessage(message),
    ToolActivityTimelineItem(:final result) => switch (result) {
      ToolCallCanceled() || null => const ActivityBadge(
        glyph: '⚠',
        accent: DetailAccent.muted,
      ),
      ToolCallFailed() => ActivityBadge.outcome(succeeded: false),
      ToolCallSucceeded() => ActivityBadge.outcome(succeeded: true),
    },
    ReasoningStubTimelineItem() => const ActivityBadge(
      glyph: '·',
      accent: DetailAccent.muted,
    ),
    ToolCallDraftTimelineItem() => const ActivityBadge(
      glyph: '·',
      accent: DetailAccent.running,
    ),
    _ => null,
  };

  /// The badge for [message], or null for words that carry no status.
  static ActivityBadge? fromAgentMessage(AgentMessage message) =>
      switch (message.body) {
        TextBody() => null,
        SettledBody(outcome: RunFinished()) => ActivityBadge.outcome(
          succeeded: true,
        ),
        SettledBody(outcome: RunFailed()) => ActivityBadge.outcome(
          succeeded: false,
        ),
        SettledBody(outcome: RunStopped()) => const ActivityBadge(
          glyph: '⚠',
          accent: DetailAccent.muted,
        ),
      };
}
