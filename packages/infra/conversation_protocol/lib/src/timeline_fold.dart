import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show
        MergedBlockStats,
        Role,
        TranscriptBlock,
        TranscriptParagraphBlock,
        TranscriptReasoningBlock,
        TranscriptToolCallBlock,
        TranscriptToolCallResponseBlock;
import 'package:conversation_protocol/src/conversation_entry.dart';
import 'package:conversation_protocol/src/conversation_timeline.dart';
import 'package:conversation_protocol/src/job_report.dart';
import 'package:conversation_protocol/src/model_snapshot.dart';
import 'package:conversation_protocol/src/running_jobs.dart';
import 'package:conversation_protocol/src/timeline_item.dart';
import 'package:tool_protocol/tool_protocol.dart'
    show JobProgress, ToolCallIdentity, ToolCallResponse;

/// Folds conversation entries into chat rows, grouped into the turns and
/// role spans they fall into. User entries become rows; a burst of assistant
/// and tool entries is split into ordered activity stubs — one
/// [ReasoningStubTimelineItem] per reasoning run, one
/// [ToolActivityTimelineItem] per tool call, with a [BackgroundJobTimelineItem]
/// tucked under the call whose work carried on — followed by the answer as a
/// [MessageTimelineItem]. Other UI-only entries become their own item kinds.
///
/// Pass [live] `true` for the in-flight turn so unresolved tool calls read as
/// running. Pass [tailOpen] `false` when something the fold cannot see — a
/// tool call still being drafted — already follows the last block, so the
/// trailing reasoning run and answer read as settled.
///
/// When streaming, pass only new entries and [trailing] activity rows. The
/// [prefix] keeps the committed rows and grouping up to their shared boundary.
ConversationTimeline foldTimeline(
  Iterable<ConversationEntry> entries, {
  ConversationTimeline prefix = ConversationTimeline.empty,
  List<TimelineItem> trailing = const [],
  bool live = false,
  Map<String, JobProgress> toolProgress = const {},
  bool tailOpen = true,
}) {
  final reports = entries.reportsByCall;
  final items = <TimelineItem>[];
  _Burst? open;

  void flush() {
    if (open == null) return;
    _splitBurst(
      open!,
      live: live,
      toolProgress: toolProgress,
      tailOpen: tailOpen,
      reports: reports,
      into: items,
    );
    open = null;
  }

  for (final entry in entries) {
    switch (entry) {
      case MessageEntry():
        switch (entry.entry.role) {
          case Role.user:
            flush();
            items.add(
              MessageTimelineItem(
                id: entry.id,
                role: Role.user,
                timestamp: entry.timestamp,
                responseId: entry.responseId,
                blocks: entry.entry.blocks,
              ),
            );
          case Role.assistant || Role.tool:
            if (open != null && open!.responseId == entry.responseId) {
              open!.blocks.addAll(entry.entry.blocks);
            } else {
              flush();
              open = _Burst(
                id: entry.id,
                timestamp: entry.timestamp,
                responseId: entry.responseId,
                blocks: [...entry.entry.blocks],
              );
            }
          case Role.system:
            break; // Summary checkpoints are CompactionEntry, not MessageEntry.
        }
      case ModelNotificationEntry():
        continue;
      case NoticeEntry():
        flush();
        items.add(
          NoticeTimelineItem(
            id: entry.id,
            timestamp: entry.timestamp,
            text: entry.text,
          ),
        );
      case ModelChangeEntry():
        flush();
        items.add(
          ModelCardTimelineItem(
            id: entry.id,
            timestamp: entry.timestamp,
            card: ModelSnapshot(
              modelId: entry.modelId,
              displayName: entry.displayName,
              contextSize: entry.contextSize,
              provider: entry.provider,
              phase: ModelCardPhase.ready,
            ),
          ),
        );
      case CompactionEntry():
        flush();
        items.add(
          CompactionMarkerTimelineItem(
            id: entry.id,
            timestamp: entry.timestamp,
            summary: entry.summary,
            tokensBefore: entry.tokensBefore,
          ),
        );
      case JobRunningInBackgroundEntry():
        if (open != null) {
          open!.jobs.add(entry);
        } else {
          items.add(_backgroundJob(entry, reports, responseId: null));
        }
      case JobReportEntry():
        flush();
        for (var index = 0; index < entry.reports.length; index++) {
          items.add(
            JobReportTimelineItem(
              id: '${entry.id}#report-$index',
              timestamp: entry.timestamp,
              report: entry.reports[index],
              responseId: entry.responseId,
            ),
          );
        }
      case AgentMessageEntry():
        flush();
        for (var index = 0; index < entry.messages.length; index++) {
          items.add(
            AgentMessageTimelineItem(
              id: '${entry.id}#message-$index',
              timestamp: entry.timestamp,
              message: entry.messages[index],
              responseId: entry.responseId,
            ),
          );
        }
    }
  }
  flush();
  items.addAll(trailing);
  return prefix.withSuffix(items);
}

/// Splits a burst's blocks into ordered stub items, appending to [into].
void _splitBurst(
  _Burst turn, {
  required bool live,
  required Map<String, JobProgress> toolProgress,
  required bool tailOpen,
  required Map<ToolCallIdentity, DeliveredJobReport> reports,
  required List<TimelineItem> into,
}) {
  final responses = <String, ToolCallResponse>{
    for (final b in turn.blocks)
      if (b is TranscriptToolCallResponseBlock) b.response.callId: b.response,
  };
  final jobsByCall = <String, JobRunningInBackgroundEntry>{
    for (final job in turn.jobs) job.job.callId: job,
  };

  final reasoning = <TranscriptReasoningBlock>[];
  final answer = <TranscriptBlock>[];
  var reasoningSeq = 0;
  var answerSeq = 0;

  // A reasoning run flushed mid-turn is settled; only one flushed at the very
  // end (nothing after it) is still running.
  void flushReasoning({required bool tail}) {
    final visible = reasoning
        .where((block) => block.text.trim().isNotEmpty)
        .toList();
    reasoning.clear();
    if (visible.isEmpty) return;
    into.add(
      ReasoningStubTimelineItem(
        id: '${turn.id}#reasoning-${reasoningSeq++}',
        timestamp: turn.timestamp,
        text: visible.map((block) => block.text).join(),
        stat: visible.map((block) => block.stat).merged,
        responseId: turn.responseId,
        running: live && tail,
      ),
    );
  }

  // An answer flushed mid-turn is settled.
  void flushAnswer({required bool tail}) {
    // drop whitespace-only paragraphs rather than render a blank assistant row.
    final visible = answer
        .where(
          (block) =>
              block is! TranscriptParagraphBlock ||
              block.text.trim().isNotEmpty,
        )
        .toList();
    answer.clear();
    if (visible.isEmpty) return;
    into.add(
      MessageTimelineItem(
        id: '${turn.id}#answer-${answerSeq++}',
        role: Role.assistant,
        timestamp: turn.timestamp,
        responseId: turn.responseId,
        blocks: visible,
        running: live && tail,
      ),
    );
  }

  for (final block in turn.blocks) {
    switch (block) {
      case TranscriptReasoningBlock():
        flushAnswer(tail: false);
        reasoning.add(block);
      case TranscriptToolCallBlock():
        flushReasoning(tail: false);
        flushAnswer(tail: false);
        final result = responses[block.toolCall.id];
        into.add(
          ToolActivityTimelineItem(
            id: '${turn.id}#tool-${block.toolCall.id}',
            timestamp: block.stat.endedAt,
            stat: block.stat,
            toolCall: block.toolCall,
            result: result,
            progress: live && result == null
                ? toolProgress[block.toolCall.id]
                : null,
            labelTemplate: block.labelTemplate,
            responseId: turn.responseId,
            running: live && result == null,
          ),
        );
        final job = jobsByCall.remove(block.toolCall.id);
        if (job != null) {
          into.add(_backgroundJob(job, reports, responseId: turn.responseId));
        }
      case TranscriptToolCallResponseBlock():
        break; // Consumed into its tool activity above.
      default:
        answer.addAll(reasoning);
        reasoning.clear();
        answer.add(block);
    }
  }
  flushReasoning(tail: tailOpen);
  flushAnswer(tail: tailOpen);
  for (final job in jobsByCall.values) {
    into.add(_backgroundJob(job, reports, responseId: turn.responseId));
  }
}

BackgroundJobTimelineItem _backgroundJob(
  JobRunningInBackgroundEntry entry,
  Map<ToolCallIdentity, DeliveredJobReport> reports, {
  required int? responseId,
}) => BackgroundJobTimelineItem(
  id: entry.id,
  timestamp: entry.timestamp,
  job: entry.job,
  responseId: responseId,
  settled: reports[entry.job.identity],
);

/// A stretch of assistant and tool entries under one `responseId`, with the
/// jobs its calls sent to the background.
class _Burst {
  _Burst({
    required this.id,
    required this.timestamp,
    required this.responseId,
    required this.blocks,
  });

  final String id;
  final DateTime timestamp;
  final int? responseId;
  final List<TranscriptBlock> blocks;

  /// Calls of this burst whose work carried on past their answer.
  final List<JobRunningInBackgroundEntry> jobs = [];
}
