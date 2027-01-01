import 'package:agent_repository/src/agent/agent_session.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show
        AgentAtBreakpoint,
        AgentCancelled,
        AgentCompactionCompleted,
        AgentCompactionFailed,
        AgentCompactionOutcome,
        AgentCompactionStarted,
        AgentCompactionSucceeded,
        AgentCompleted,
        AgentFailed,
        AgentHandle,
        AgentImageNotice,
        AgentNeedsCompactionPrompt,
        AgentPrefillProgress,
        AgentReasoningDelta,
        AgentRunFailureReason,
        AgentRuntimeEvent,
        AgentStarted,
        AgentSummaryDelta,
        AgentSummaryReasoningDelta,
        AgentTextDelta,
        AgentToolCallEmitted,
        AgentToolCallStarted,
        AgentToolResponseApplied,
        AgentUpdated,
        BlockStat,
        ImageStage,
        Role,
        ToolCall,
        ToolCallResponse,
        Transcript,
        TranscriptBlock,
        TranscriptBlockId,
        TranscriptEntry,
        TranscriptEntryId,
        TranscriptParagraphBlock,
        TranscriptReasoningBlock,
        TranscriptToolCallBlock,
        TranscriptToolCallResponseBlock;
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart' show JobProgress;

/// Outcome of feeding one [AgentRuntimeEvent] to a [TurnProjector].
@model
sealed class TurnProjection {
  const TurnProjection();
}

/// The active turn advanced; the repository should re-emit state.
@model
final class TurnProgressed extends TurnProjection {
  const TurnProgressed([this.output]);
  final TurnEvent? output;
}

/// A tool call surfaced from the model's stream.
@model
final class TurnToolCallEmitted extends TurnProjection {
  const TurnToolCallEmitted(this.toolCall);
  final ToolCall toolCall;
}

/// The agent paused for tool results and follow-up messages.
@model
final class TurnAtBreakpoint extends TurnProjection {
  const TurnAtBreakpoint(this.agent, this.toolCalls);
  final AgentHandle agent;
  final List<ToolCall> toolCalls;
}

/// The agent's compaction is paused waiting for summarizer prompt content.
@model
final class TurnNeedsCompactionPrompt extends TurnProjection {
  const TurnNeedsCompactionPrompt(this.agent);
  final AgentHandle agent;
}

/// The turn finished successfully; commit and persist.
@model
final class TurnCompletedProjection extends TurnProjection {
  const TurnCompletedProjection();
}

/// The turn was cancelled; commit the partial turn and idle.
@model
final class TurnCancelledProjection extends TurnProjection {
  const TurnCancelledProjection();
}

/// The turn failed; surface [reason]/[message] and idle.
@model
final class TurnFailedProjection extends TurnProjection {
  const TurnFailedProjection(this.reason, this.message);
  final AgentRunFailureReason reason;
  final String? message;
}

/// An in-isolate compaction pass produced a rolling [summary], folding
/// [tokensBefore] tokens of prefix into rolling memory.
@model
final class CompactionCommitted extends TurnProjection {
  const CompactionCommitted(this.summary, this.tokensBefore);
  final String summary;
  final int tokensBefore;
}

/// The event has no bearing on chat state.
@model
final class TurnProjectionIgnored extends TurnProjection {
  const TurnProjectionIgnored();
}

/// Projects the unfinished part of one turn. Committed entries stay in the
/// journal, even when the runtime sends a complete transcript.
@PartOf(AgentSession)
final class TurnProjector {
  TurnProjector({required this.responseId, required this.committedLength});

  final int responseId;
  final int committedLength;
  final _entries = <TranscriptEntryId, TranscriptEntry>{};
  List<TranscriptEntry>? _snapshot;
  final List<String> _alerts = [];
  final toolProgress = <String, JobProgress>{};
  String? _liveSummary;
  String? _liveSummaryReasoning;
  double? _prefillFraction;
  ImageStage? _imageStage;
  ImageStage? get imageStage => _imageStage;
  void _clearPrefill() {
    _imageStage = null;
    _prefillFraction = null;
  }

  TurnActivity _activity = TurnActivity.thinking;
  int? _compactionTokensBefore;

  List<String> get alerts => _alerts;
  String? get liveSummary => _liveSummary;

  /// The summarizer's reasoning-channel stream for the in-flight compaction.
  /// Non-null once the model emits analysis tokens; distinct from
  /// [liveSummary], which is the final-channel summary output.
  String? get liveSummaryReasoning => _liveSummaryReasoning;

  /// What the turn is doing right now, folded from the events so far.
  TurnActivity get activity => _activity;

  /// The pre-fold used-token count of the in-flight compaction, if any.
  int? get compactionTokensBefore => _compactionTokensBefore;

  /// Prompt prefill progress `[0, 1)`, non-null only while the model is still
  /// reprocessing the prompt with nothing to stream yet.
  double? get prefillFraction => _prefillFraction;

  /// An immutable snapshot of just this turn, in transcript order.
  List<TranscriptEntry> get turnEntries =>
      _snapshot ??= List.unmodifiable(_entries.values);

  /// Appends a system alert string to the turn.
  void addAlert(String text) => _alerts.add(text);

  TurnProjection apply(AgentRuntimeEvent event) {
    switch (event) {
      case AgentStarted(:final transcript):
        _replaceSuffix(transcript);
        return const TurnProgressed();
      case AgentTextDelta(
            :final timestamp,
            :final entryId,
            :final blockId,
            :final text,
          )
          when text.isNotEmpty:
        _clearPrefill();
        if (text.trim().isNotEmpty) _activity = TurnActivity.responding;
        _patchText(entryId, blockId, text, at: timestamp, reasoning: false);
        return TurnProgressed(TurnText(text));
      case AgentReasoningDelta(
            :final timestamp,
            :final entryId,
            :final blockId,
            :final text,
          )
          when text.isNotEmpty:
        _clearPrefill();
        _activity = TurnActivity.thinking;
        _patchText(entryId, blockId, text, at: timestamp, reasoning: true);
        return const TurnProgressed();
      case AgentImageNotice(:final message):
        if (_alerts.contains(message)) return const TurnProjectionIgnored();
        addAlert(message);
        return TurnProgressed(TurnText('[$message]\n'));
      case AgentToolCallStarted():
        _clearPrefill();
        _activity = TurnActivity.draftingToolCall;
        return const TurnProgressed();
      case AgentToolCallEmitted(
        :final timestamp,
        :final entryId,
        :final blockId,
        :final toolCall,
      ):
        _clearPrefill();
        _activity = TurnActivity.executingTools;
        _putBlock(
          entryId,
          TranscriptToolCallBlock(
            id: blockId,
            toolCall: toolCall,
            stat: BlockStat(startedAt: timestamp, endedAt: timestamp),
          ),
        );
        return TurnToolCallEmitted(toolCall);
      case AgentSummaryDelta(:final text):
        _clearPrefill();
        _liveSummary = '${_liveSummary ?? ''}$text';
        return const TurnProgressed();
      case AgentSummaryReasoningDelta(:final text):
        _clearPrefill();
        _liveSummaryReasoning = '${_liveSummaryReasoning ?? ''}$text';
        return const TurnProgressed();
      case AgentPrefillProgress(
        :final completed,
        :final total,
        :final imageStage,
      ):
        final fraction = imageStage == null && total > 0 && completed < total
            ? completed / total
            : null;
        if (_prefillFraction == fraction && _imageStage == imageStage) {
          return const TurnProjectionIgnored();
        }
        _imageStage = imageStage;
        _prefillFraction = fraction;
        return const TurnProgressed();
      case AgentCompactionStarted(:final tokensBefore):
        _activity = TurnActivity.compacting;
        _compactionTokensBefore = tokensBefore;
        return const TurnProgressed();
      case AgentCompactionCompleted(:final outcome):
        return _onCompaction(outcome);
      case AgentAtBreakpoint(:final agent, :final entry, :final toolCalls):
        if (entry != null) _upsertEntry(entry);
        return TurnAtBreakpoint(agent, toolCalls);
      case AgentNeedsCompactionPrompt(:final agent):
        return TurnNeedsCompactionPrompt(agent);
      case AgentToolResponseApplied(
        :final entryId,
        :final blockId,
        :final response,
      ):
        toolProgress.remove(response.callId);
        _applyToolResponse(entryId, blockId, response);
        return TurnProgressed(TurnReply(response));
      case AgentUpdated(:final transcript):
        _replaceSuffix(transcript);
        _activity = TurnActivity.thinking;
        return const TurnProgressed();
      case AgentCompleted(:final transcript):
        _replaceSuffix(transcript);
        return const TurnCompletedProjection();
      case AgentCancelled(:final transcript):
        _replaceSuffix(transcript);
        return const TurnCancelledProjection();
      case AgentFailed(:final reason, :final message):
        return TurnFailedProjection(reason, message);
      case _:
        return const TurnProjectionIgnored();
    }
  }

  void _replaceSuffix(Transcript transcript) {
    _snapshot = null;
    _entries.clear();
    final entries = transcript.entries;
    for (var index = committedLength; index < entries.length; index++) {
      final entry = entries[index];
      _entries[entry.id] = entry;
    }
  }

  void _upsertEntry(TranscriptEntry entry) {
    _snapshot = null;
    _entries[entry.id] = entry;
  }

  void _putBlock(
    TranscriptEntryId entryId,
    TranscriptBlock block, {
    String? toolName,
  }) {
    final entry = _entries[entryId];
    final blocks = [...?entry?.blocks];
    final index = blocks.indexWhere((b) => b.id == block.id);
    if (index >= 0) {
      blocks[index] = block;
    } else {
      blocks.add(block);
    }
    _upsertEntry(
      TranscriptEntry(
        id: entryId,
        role: entry?.role ?? (toolName == null ? Role.assistant : Role.tool),
        name: entry?.name ?? toolName,
        blocks: blocks,
      ),
    );
  }

  void _patchText(
    TranscriptEntryId entryId,
    TranscriptBlockId blockId,
    String delta, {
    required DateTime at,
    required bool reasoning,
  }) {
    final existing = _entries[entryId]?.blocks
        .where((b) => b.id == blockId)
        .firstOrNull;
    final text = switch (existing) {
      TranscriptParagraphBlock(:final text) => '$text$delta',
      TranscriptReasoningBlock(:final text) => '$text$delta',
      _ => delta,
    };
    final stat = BlockStat(
      startedAt: existing?.stat?.startedAt ?? at,
      endedAt: at,
    );
    _putBlock(
      entryId,
      reasoning
          ? TranscriptReasoningBlock(id: blockId, text: text, stat: stat)
          : TranscriptParagraphBlock(id: blockId, text: text, stat: stat),
    );
  }

  void _applyToolResponse(
    TranscriptEntryId entryId,
    TranscriptBlockId blockId,
    ToolCallResponse response,
  ) {
    _putBlock(
      entryId,
      TranscriptToolCallResponseBlock(id: blockId, response: response),
      toolName: response.toolName,
    );
  }

  TurnProjection _onCompaction(AgentCompactionOutcome outcome) {
    final tokensBefore = _compactionTokensBefore ?? 0;
    _liveSummary = null;
    _liveSummaryReasoning = null;
    _activity = TurnActivity.thinking;
    _compactionTokensBefore = null;
    _clearPrefill();
    return switch (outcome) {
      AgentCompactionSucceeded(:final summary) => CompactionCommitted(
        summary,
        tokensBefore,
      ),
      AgentCompactionFailed() => const TurnProgressed(),
    };
  }
}
