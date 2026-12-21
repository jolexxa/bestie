import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show
        BlockStat,
        ImageStage,
        MergedBlockStats,
        Role,
        TranscriptBlock,
        TranscriptParagraphBlock,
        TranscriptReasoningBlock,
        composeCompactionMemoryText;
import 'package:conversation_protocol/src/agent_message.dart';
import 'package:conversation_protocol/src/job_report.dart';
import 'package:conversation_protocol/src/model_snapshot.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// View-facing timeline element for the chat list.
@model
sealed class TimelineItem {
  const TimelineItem();

  String get id;

  /// The turn this row belongs to, by the id the session gave it; null for
  /// a marker, which lands between or among turns on its own.
  int? get responseId;

  /// Extra selectable sub-slots beneath this row, on top of the row
  /// itself. Default 0 — the row is selectable as a single slot.
  ///
  /// A row with `N` selectable children (e.g. a message with `N`
  /// attachments) returns `N`, contributing `1 + N` total cursor
  /// positions: `subIndex = 0` is the row itself, `subIndex = 1..N`
  /// address the children in their natural order.
  int get childSelectionCount => 0;
}

/// A live timeline row that can display prompt-prefill progress while the model
/// reprocesses context for it.
mixin Prefillable {
  /// Prompt prefill progress `[0, 1)`, or null when not reprocessing.
  double? get prefillFraction;
}

/// A single chat row carrying transcript blocks: one user entry, or a
/// whole turn's assistant and tool entries merged by `responseId`.
@model
final class MessageTimelineItem extends TimelineItem {
  const MessageTimelineItem({
    required this.id,
    required this.role,
    required this.timestamp,
    required this.blocks,
    this.responseId,
    this.running = false,
  });

  @override
  final String id;

  /// Message role.
  final Role role;

  final DateTime timestamp;

  @override
  final int? responseId;
  final List<TranscriptBlock> blocks;

  /// True while [blocks] are still being appended to.
  final bool running;

  /// Convenience: concatenates all paragraph blocks.
  String get text =>
      blocks.whereType<TranscriptParagraphBlock>().map((b) => b.text).join();

  /// The reasoning that produced this message, when it came with one.
  Reasoning? get reasoning {
    final reasoning = blocks
        .whereType<TranscriptReasoningBlock>()
        .where((block) => block.text.trim().isNotEmpty)
        .toList();
    if (reasoning.isEmpty) return null;
    return Reasoning(
      text: reasoning.map((block) => block.text).join(),
      stat: reasoning.map((block) => block.stat).merged,
    );
  }
}

/// A reasoning run and what it cost, as the message it produced carries it.
@model
final class Reasoning {
  const Reasoning({required this.text, required this.stat});

  final String text;

  /// Timing and token stats of the run; null when none were recorded.
  final BlockStat? stat;
}

/// A single unit of assistant activity within a turn — one reasoning run or
/// one tool call — shown as a one-line stub in the chat list, with its full
/// content in the details pane on selection.
@model
sealed class ActivityStubTimelineItem extends TimelineItem {
  const ActivityStubTimelineItem({
    required this.id,
    required this.timestamp,
    this.responseId,
    this.running = false,
  });

  @override
  final String id;
  final DateTime timestamp;

  @override
  final int? responseId;

  /// True while still in flight — live turns only.
  final bool running;
}

/// One reasoning run, shown as a `Thought for …` stub.
@model
final class ReasoningStubTimelineItem extends ActivityStubTimelineItem
    with Prefillable {
  const ReasoningStubTimelineItem({
    required super.id,
    required super.timestamp,
    required this.text,
    this.stat,
    super.responseId,
    super.running,
    this.prefillFraction,
    this.imageStage,
  });

  /// The coalesced reasoning text.
  final String text;

  /// Timing and token stats for the reasoning run.
  final BlockStat? stat;

  @override
  final double? prefillFraction;
  final ImageStage? imageStage;
}

/// One tool call paired with its result.
@model
final class ToolActivityTimelineItem extends ActivityStubTimelineItem {
  const ToolActivityTimelineItem({
    required super.id,
    required super.timestamp,
    required this.stat,
    required this.toolCall,
    this.result,
    this.progress,
    this.labelTemplate,
    super.responseId,
    super.running,
  });

  /// Timing and tokens for how long it took the model to generate this block.
  final BlockStat stat;

  final ToolCall toolCall;

  /// The call's terminal response, once it has landed.
  final ToolCallResponse? result;
  final JobProgress? progress;

  /// Denormalized label template (e.g. `'Read ${path:basename}'`), interpolated
  /// against [toolCall]'s arguments. Null falls back to the tool name.
  final String? labelTemplate;
}

/// One call whose work carried on after it answered, shown as a stub that
/// reads as in progress until its report lands.
@model
final class BackgroundJobTimelineItem extends ActivityStubTimelineItem {
  const BackgroundJobTimelineItem({
    required super.id,
    required super.timestamp,
    required this.job,
    super.responseId,
    this.settled,
  });

  final JobRunningInBackground job;

  /// The report that finished this job off, or null while it is still going.
  final DeliveredJobReport? settled;
}

/// The frontier row while the model is still writing a tool call.
@model
final class ToolCallDraftTimelineItem extends TimelineItem {
  const ToolCallDraftTimelineItem({
    required this.id,
    required this.timestamp,
    this.responseId,
  });

  @override
  final String id;
  final DateTime timestamp;

  @override
  final int? responseId;
}

/// A UI-only system notice row (welcome / reset / alert lines).
@model
final class NoticeTimelineItem extends TimelineItem {
  const NoticeTimelineItem({
    required this.id,
    required this.timestamp,
    required this.text,
  });

  @override
  final String id;
  final DateTime timestamp;
  final String text;

  @override
  int? get responseId => null;
}

/// A model card row: a persisted model change, or the live runtime model
/// status.
@model
final class ModelCardTimelineItem extends TimelineItem {
  const ModelCardTimelineItem({
    required this.id,
    required this.timestamp,
    required this.card,
  });

  @override
  final String id;
  final DateTime timestamp;
  final ModelSnapshot card;

  @override
  int? get responseId => null;
}

/// The visible compaction frontier marker.
@model
final class CompactionMarkerTimelineItem extends TimelineItem {
  CompactionMarkerTimelineItem({
    required this.id,
    required this.timestamp,
    required this.summary,
    required this.tokensBefore,
    this.summaryReasoning = '',
    this.running = false,
  });

  @override
  final String id;
  final DateTime timestamp;

  /// The rolling memory note shown to the model. Streams in while [running].
  final String summary;

  /// The summarizer's reasoning-channel stream, captured live while [running].
  /// Empty for committed markers — reasoning is not persisted with the fold.
  final String summaryReasoning;

  /// Real prefix-token cost of everything folded into this summary.
  final int tokensBefore;

  /// True while the compaction is still folding — summary streaming, context
  /// reprocessing (live turns only). A committed marker is never running.
  final bool running;

  /// What the model reads for this marker.
  late final String modelText = composeCompactionMemoryText(summary);

  @override
  int? get responseId => null;
}

/// One settled background job report, shown as a one-line stub in the chat
/// list.
@model
final class JobReportTimelineItem extends TimelineItem {
  const JobReportTimelineItem({
    required this.id,
    required this.timestamp,
    required this.report,
    this.responseId,
  });

  @override
  final String id;
  final DateTime timestamp;
  final DeliveredJobReport report;

  @override
  final int? responseId;
}

/// One message from another agent, shown as a one-line stub in the chat list.
@model
final class AgentMessageTimelineItem extends TimelineItem {
  const AgentMessageTimelineItem({
    required this.id,
    required this.timestamp,
    required this.message,
    this.responseId,
  });

  @override
  final String id;
  final DateTime timestamp;
  final AgentMessage message;

  @override
  final int? responseId;
}
