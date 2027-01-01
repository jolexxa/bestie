import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/src/turn/tool_label_denormalizer.dart';
import 'package:agentic_session/src/turn/turn_projector.dart';
import 'package:clock/clock.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Orders one turn's rows for both the live suffix and durable steps.
/// Admitted messages and tool replies already have immutable identities.
final class TurnRows {
  TurnRows({
    required this.projector,
    required this.tools,
    required this.startedAt,
  });

  final TurnProjector projector;
  final ToolDefinitions tools;
  final DateTime startedAt;
  final _resumes = <_ResumeMarker>[];
  final _jobs = <JobRunningInBackground>[];
  final _compactions = <CompactionEntry>[];
  final _deliveries = <String, ConversationEntry>{};

  void resume(ModelChangeEntry entry) =>
      _resumes.add(_ResumeMarker(projector.turnEntries.length, entry));

  void background(JobRunningInBackground job) => _jobs.add(job);

  void admit(Iterable<ConversationEntry> rows) {
    for (final row in rows) {
      _deliveries[row.id] = row;
    }
  }

  void compact(CompactionEntry entry) => _compactions.add(entry);

  ConversationTimeline timeline(
    ConversationTimeline prefix,
    ModelCardTimelineItem? status,
  ) => foldTimeline(
    _ordered(startedAt, trailing: true).toList(),
    prefix: prefix,
    trailing: [..._frontierRow(projector, startedAt), ?status],
    live: true,
    toolProgress: projector.toolProgress,
    tailOpen: projector.activity != TurnActivity.draftingToolCall,
  );

  List<ConversationEntry> remaining(
    Map<String, ConversationEntry> existing, {
    bool complete = false,
  }) {
    const lexer = TranscriptBlockLexer();
    return [
      for (final row in _ordered(clock.now(), trailing: complete))
        if (!existing.containsKey(row.id))
          if (row is! MessageEntry)
            row
          else if (row.entry.role == Role.assistant)
            row.copyWith(entry: lexer.lexEntry(row.entry)),
    ];
  }

  Iterable<ConversationEntry> _ordered(
    DateTime timestamp, {
    required bool trailing,
  }) sync* {
    final entries = labelTurnEntries(
      projector.turnEntries,
      tools.definitionFor,
    );
    final pending = {for (final job in _jobs) job.callId: job};
    final waiting = {..._deliveries};
    final awaiting = <String>{};
    var resume = 0;
    var fold = 0;
    for (var index = 0; index < entries.length; index++) {
      final entry = entries[index];
      while (resume < _resumes.length &&
          _resumes[resume].offset <= index &&
          awaiting.isEmpty) {
        yield _resumes[resume++].entry;
      }
      final key = entry.id.value.uuid;
      final summary = entry.blocks
          .whereType<TranscriptSummaryBlock>()
          .firstOrNull;
      if (entry.role == Role.system && summary != null) {
        final cost = fold < _compactions.length
            ? _compactions[fold++].tokensBefore
            : 0;
        yield CompactionEntry(
          id: key,
          timestamp: timestamp,
          summary: summary.text,
          retainedEntries: summary.retainedEntries,
          tokensBefore: cost,
        );
        continue;
      }
      yield waiting.remove(key) ??
          MessageEntry(
            id: key,
            timestamp: timestamp,
            entry: entry,
            responseId: projector.responseId,
          );
      for (final call in entry.toolCallBlocks) {
        awaiting.add(call.toolCall.id);
      }
      for (final reply in entry.toolResponseBlocks) {
        final id = reply.response.callId;
        awaiting.remove(id);
        if (pending.remove(id) case final job?) yield jobEntry(job, timestamp);
      }
    }
    for (final marker in _resumes.skip(resume)) {
      yield marker.entry;
    }
    if (trailing) yield* _compactions.skip(fold);
    for (final job in pending.values) {
      yield jobEntry(job, timestamp);
    }
    yield* waiting.values;
  }

  static JobRunningInBackgroundEntry jobEntry(
    JobRunningInBackground job,
    DateTime timestamp,
  ) => JobRunningInBackgroundEntry(
    id: job.callId,
    timestamp: timestamp,
    job: job,
  );

  /// The single row past the last streamed block: an in-flight compaction
  /// marker while folding (summary streaming, context reprocessing), the
  /// tool call being drafted, or a neutral pending-response stub while the
  /// main prompt reprocesses.
  List<TimelineItem> _frontierRow(
    TurnProjector projector,
    DateTime timestamp,
  ) => switch (projector.activity) {
    TurnActivity.compacting => [
      CompactionMarkerTimelineItem(
        id: 'live-compaction-active',
        timestamp: timestamp,
        summary: projector.liveSummary ?? '',
        summaryReasoning: projector.liveSummaryReasoning ?? '',
        tokensBefore: projector.compactionTokensBefore ?? 0,
        running: true,
      ),
    ],
    TurnActivity.draftingToolCall => [
      ToolCallDraftTimelineItem(
        id: 'live-tool-draft',
        timestamp: timestamp,
        responseId: projector.responseId,
      ),
    ],
    TurnActivity.thinking when _stepHasNothingYet(projector) => [
      ReasoningStubTimelineItem(
        id: 'live-thinking',
        timestamp: timestamp,
        text: '',
        responseId: projector.responseId,
        running: true,
        prefillFraction: projector.prefillFraction,
        imageStage: projector.imageStage,
      ),
    ],
    TurnActivity.thinking ||
    TurnActivity.responding ||
    TurnActivity.executingTools => const [],
  };

  /// True until the step in flight streams its first block.
  bool _stepHasNothingYet(TurnProjector projector) {
    TranscriptBlock? last;
    for (final te in projector.turnEntries) {
      if (te.role == Role.user) continue;
      for (final block in te.blocks) {
        last = block;
      }
    }
    return last == null || last is TranscriptToolCallResponseBlock;
  }
}

final class _ResumeMarker {
  const _ResumeMarker(this.offset, this.entry);
  final int offset;
  final ModelChangeEntry entry;
}
