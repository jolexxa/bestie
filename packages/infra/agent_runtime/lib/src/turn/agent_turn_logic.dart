import 'package:agent_runtime/src/mapping/completion_request_builder.dart';
import 'package:agent_runtime/src/mapping/tool_mapper.dart';
import 'package:agent_runtime/src/submission/submission_plan.dart';
import 'package:agent_runtime/src/turn/agent_turn_data.dart';
import 'package:agent_runtime/src/turn/agent_turn_input.dart';
import 'package:agent_runtime/src/turn/agent_turn_output.dart';
import 'package:agent_runtime/src/turn/step_images.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:clock/clock.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:logic_blocks/logic_blocks.dart';

/// One agent turn against a completion endpoint: stream a step, pause for tool
/// results or a compaction prompt, repeat until the model stops calling
/// tools.
final class AgentTurnLogic extends LogicBlock<AgentTurnState> {
  AgentTurnLogic({required AgentTurnData data}) {
    set(data);
    set(PreparingStepState());
    set(AdmittingStepState());
    set(ResolvingImagesState());
    set(PlanningSubmissionState());
    set(AwaitingAdmissionState());
    set(AcknowledgingSubmissionState());
    set(StreamingState());
    set(AwaitingToolsState());
    set(AwaitingCheckpointState());
    set(AwaitingCompactionPromptState());
    set(SummarizingState());
    set(CompletedState());
    set(CancelledState());
    set(FailedState());
  }

  @override
  Transition getInitialState() => to<PreparingStepState>();
}

sealed class AgentTurnState extends StateLogic<AgentTurnState> {
  AgentTurnData get data => get<AgentTurnData>();

  DateTime get stamp => clock.now();
}

/// A turn that can still be cancelled.
sealed class ActiveState extends AgentTurnState {
  ActiveState() {
    on<CancelRequested>((_) => _cancel());
  }

  static const _requestBuilder = CompletionRequestBuilder();

  Transition _cancel() {
    final step = data.step;
    if (step?.interrupted case final entry?) data.append([entry]);
    data
      ..step = null
      ..compaction = null;
    output(
      AgentCancelled(
        timestamp: stamp,
        agent: data.handle,
        transcript: data.transcript,
      ),
    );
    return to<CancelledState>();
  }

  Transition fail(AgentRunFailureReason reason, String message) {
    output(
      AgentFailed(
        timestamp: stamp,
        agent: data.handle,
        reason: reason,
        message: message,
      ),
    );
    return to<FailedState>();
  }

  Transition startStep({required bool opening}) {
    if (data.needsCompaction) return to<AwaitingCompactionPromptState>();
    final frame = StepFrame(entryId: TranscriptEntryId.v7());
    data.step = frame;
    if (opening) return announceStep();
    output(AdmitStep(frame.entryId));
    return to<AdmittingStepState>();
  }

  Transition announceStep() {
    output(
      AgentStepStarted(
        timestamp: stamp,
        agent: data.handle,
        entryId: data.step!.entryId,
      ),
    );
    return prepareImages();
  }

  Transition prepareImages() {
    final plan = ImagePlan(
      data.transcript,
      data.retainedEntries,
      data.excludedImages,
    );
    if (plan.items.isNotEmpty) {
      if (data.supportsImages) {
        output(ResolveImages(plan));
        return to<ResolvingImagesState>();
      }
      notice('Image snapshots omitted for this text-only model.');
    }
    return planStep();
  }

  void notice(String message) {
    if (!data.imageNotices.add(message)) return;
    output(
      AgentImageNotice(timestamp: stamp, agent: data.handle, message: message),
    );
  }

  Transition planStep([StepImages? images]) {
    data.submittedImages = images?.included ?? const [];
    final request = _requestBuilder.step(
      data,
      images: images?.parts ?? const {},
    );
    output(PlanSubmission(stepId: data.step!.entryId, request: request));
    return to<PlanningSubmissionState>();
  }

  Transition checkpoint(TranscriptEntryId id, {TranscriptEntry? entry}) {
    data
      ..step = null
      ..checkpointId = id;
    output(
      AgentCheckpointRequested(
        timestamp: stamp,
        agent: data.handle,
        stepId: id,
        entry: entry,
      ),
    );
    return to<AwaitingCheckpointState>();
  }

  Transition complete() {
    output(
      AgentCompleted(
        timestamp: stamp,
        agent: data.handle,
        transcript: data.transcript,
        report: data.report,
      ),
    );
    return to<CompletedState>();
  }

  void requestCompletion(CompletionRequest request) {
    output(
      CompletionRequested(
        completionId: ++data.completionId,
        entries: data.step?.candidate?.includedEntries ?? const [],
        request: request,
      ),
    );
  }

  CompletionRequest summaryRequest() => _requestBuilder.summary(data);
}

/// A state fed by a completion stream; events from an earlier stream are
/// ignored.
sealed class ReceivingState extends ActiveState {
  ReceivingState() {
    on<CompletionEventReceived>(
      (input) => input.completionId == data.completionId
          ? onEvent(input.event)
          : toSelf(),
    );
    on<CompletionStreamEnded>(
      (input) =>
          input.completionId == data.completionId ? onStreamEnded() : toSelf(),
    );
    on<CompletionStreamErrored>(
      (input) => input.completionId == data.completionId
          ? onStreamErrored(input.error)
          : toSelf(),
    );
  }

  Transition onEvent(CompletionEvent event);

  Transition onStreamEnded();

  Transition reportPrefill(CompletionPrefillProgressed event) {
    output(
      AgentPrefillProgress(
        timestamp: stamp,
        agent: data.handle,
        completed: event.processed,
        imageStage: event.imageStage,
        total: event.total,
      ),
    );
    return toSelf();
  }

  Transition onStreamErrored(Object error);

  Transition recordUsage(CompletionUsageReported event) {
    final usage = AgentUsage(
      promptTokens: event.promptTokens,
      completionTokens: event.completionTokens,
    );
    data
      ..usage = usage
      ..generatedTokensTotal += event.completionTokens;
    output(
      AgentTelemetryUpdated(
        timestamp: stamp,
        agent: data.handle,
        telemetry: data.telemetry(),
      ),
    );
    output(UsageChanged(usage));
    reportSpend(event);
    return toSelf();
  }

  void reportSpend(CompletionUsageReported event) {
    if (event.cost case final cost?) output(SpendReported(cost));
  }
}

final class PreparingStepState extends ActiveState {
  PreparingStepState() {
    on<StepRequested>((_) {
      output(
        AgentStarted(
          timestamp: stamp,
          agent: data.handle,
          transcript: data.transcript,
        ),
      );
      return switch (data.goal) {
        TurnGoal.respond => startStep(opening: true),
        TurnGoal.compact => to<AwaitingCompactionPromptState>(),
      };
    });
  }
}

sealed class PreparingState extends ActiveState {
  PreparingState() {
    on<SubmissionPreparationFailed>(
      (_) => fail(
        AgentRunFailureReason.loopFailed,
        'Could not prepare the submission.',
      ),
    );
  }
}

sealed class PreparingSubmissionState extends PreparingState {
  PreparingSubmissionState() {
    on<InterruptRequested>((_) {
      return checkpoint(data.step!.entryId);
    });
  }
}

final class AdmittingStepState extends PreparingState {
  AdmittingStepState() {
    on<StepAdmissionResolved>((input) {
      if (input.stepId != data.step!.entryId) return toSelf();
      switch (input.result) {
        case StepRefused(:final reason):
          return fail(AgentRunFailureReason.loopFailed, reason);
        case StepAdmitted(:final entries):
          if (entries.isNotEmpty) {
            data.append(entries);
            output(
              AgentUpdated(
                timestamp: stamp,
                agent: data.handle,
                transcript: data.transcript,
              ),
            );
          }
          return announceStep();
      }
    });
  }
}

final class ResolvingImagesState extends PreparingSubmissionState {
  ResolvingImagesState() {
    on<ImagesResolved>((input) {
      final images = input.result;
      if (images.overflow &&
          data.admissionRatio != null &&
          images.included.any((item) => item.foldable)) {
        data.step = null;
        return to<AwaitingCompactionPromptState>();
      }
      images.notices.forEach(notice);
      return planStep(images);
    });
  }
}

final class PlanningSubmissionState extends PreparingSubmissionState {
  PlanningSubmissionState() {
    on<SubmissionPlanned>((input) {
      switch (input.result) {
        case SubmissionPlanningCancelled():
          return _cancel();
        case final SubmissionPlan plan:
          if (plan.includedEntries.isNotEmpty) data.step!.candidate = plan;
          requestCompletion(plan.request);
          return to<AwaitingAdmissionState>();
      }
    });
  }
}

/// Only the first response can reject a submission before generation.
/// Once admitted, even a late context error must not replay the step.
final class AwaitingAdmissionState extends StreamingState {
  @override
  Transition onEvent(CompletionEvent event) {
    final candidate = step.candidate;
    if (event case CompletionFailed(:final failure)) {
      step.candidate = null;
      if (candidate != null &&
          failure.kind == CompletionFailureKind.contextLengthExceeded) {
        requestCompletion(candidate.requiredRequest);
        return toSelf();
      }
      return _reject(failure);
    }
    if (candidate != null) {
      output(
        SubmissionAccepted(data.completionId, candidate.includedEntries, event),
      );
      return to<AcknowledgingSubmissionState>();
    }
    input(
      CompletionEventReceived(completionId: data.completionId, event: event),
    );
    return to<StreamingState>();
  }

  Transition _reject(CompletionFailure failure) => switch (failure) {
    CompletionFailure(image: final issue?)
        when issue.index >= 0 && issue.index < data.submittedImages.length =>
      _omitImage(issue, failure.message),
    CompletionFailure(
      kind: CompletionFailureKind.contextLengthExceeded,
      promptTokens: != null,
    )
        when data.admissionRatio != null =>
      _compactBeforePrefill(failure),
    CompletionFailure(
      kind: CompletionFailureKind.contextLengthExceeded,
      promptTokens: != null,
    )
        when data.exactAdmission && data.submittedImages.isNotEmpty =>
      _omitImage(
        ImageRejection(
          data.submittedImages.length - 1,
          ImageRejectionKind.budget,
        ),
        'Image exceeds the remaining context. Try fewer or smaller images.',
      ),
    _ => super.onEvent(CompletionFailed(failure)),
  };

  Transition _omitImage(ImageRejection issue, String message) {
    final submitted = data.submittedImages;
    final failed = submitted[issue.index];
    if (issue.kind == ImageRejectionKind.budget &&
        data.admissionRatio != null &&
        submitted.take(issue.index + 1).any((image) => image.foldable)) {
      data.step = null;
      return to<AwaitingCompactionPromptState>();
    }
    data.excludedImages[failed.key] = message;
    return prepareImages();
  }

  Transition _compactBeforePrefill(CompletionFailure failure) {
    data
      ..admissionFailure = failure
      ..step = null;
    return to<AwaitingCompactionPromptState>();
  }
}

/// Pause output until the owner acknowledges this exact submission.
final class AcknowledgingSubmissionState extends PreparingSubmissionState {
  AcknowledgingSubmissionState() {
    on<SubmissionAcknowledged>((acknowledgment) {
      if (acknowledgment.completionId != data.completionId) return toSelf();
      if (!acknowledgment.saved) {
        return fail(
          AgentRunFailureReason.loopFailed,
          'Could not save the submitted context.',
        );
      }
      data.step!.candidate = null;
      input(
        CompletionEventReceived(
          completionId: acknowledgment.completionId,
          event: acknowledgment.first,
        ),
      );
      return to<StreamingState>();
    });
  }
}

final class StreamingState extends ReceivingState {
  StreamingState() {
    on<InterruptRequested>((_) => _interrupt());
  }

  StepFrame get step => data.step!;

  /// Ends the step with what has streamed so far.
  Transition _interrupt() {
    final entry = step.interrupted;
    if (entry != null) data.append([entry]);
    return checkpoint(step.entryId, entry: entry);
  }

  @override
  Transition onEvent(CompletionEvent event) => switch (event) {
    _ when step.stop != null => fail(
      AgentRunFailureReason.loopFailed,
      'Unexpected output after completion.',
    ),
    CompletionPrefillProgressed() => reportPrefill(event),
    CompletionTextDelta(:final text, :final tokens) => _appendText(
      text,
      reasoning: false,
      tokens: tokens,
    ),
    CompletionReasoningDelta(:final text, :final tokens) => _appendText(
      text,
      reasoning: true,
      tokens: tokens,
    ),
    CompletionToolCallStarted(:final name) => _startToolCall(name),
    CompletionToolCallEmitted(:final call, :final tokens) => _addToolCall(
      call,
      tokens: tokens,
    ),
    CompletionUsageReported() => _recordStepUsage(event),
    CompletionFinished(:final reason) => _recordStop(reason),
    CompletionFailed(:final failure) => fail(
      AgentRunFailureReason.loopFailed,
      '${failure.kind.name}: ${failure.message}',
    ),
  };

  Transition _startToolCall(String name) {
    step.announcements.add(name);
    output(
      AgentToolCallStarted(timestamp: stamp, agent: data.handle, name: name),
    );
    return toSelf();
  }

  Transition _appendText(
    String text, {
    required bool reasoning,
    required int? tokens,
  }) {
    if (text.isEmpty) return toSelf();
    final at = stamp;
    final blockId = step.appendText(
      text,
      reasoning: reasoning,
      at: at,
      tokens: tokens,
    );
    output(
      reasoning
          ? AgentReasoningDelta(
              timestamp: at,
              agent: data.handle,
              entryId: step.entryId,
              blockId: blockId,
              text: text,
            )
          : AgentTextDelta(
              timestamp: at,
              agent: data.handle,
              entryId: step.entryId,
              blockId: blockId,
              text: text,
            ),
    );
    return toSelf();
  }

  Transition _addToolCall(CompletionToolCall call, {required int? tokens}) {
    final at = stamp;
    if (!step.wireIds.add(call.id)) {
      return fail(AgentRunFailureReason.loopFailed, 'Duplicate tool call id.');
    }
    final mapping = toToolCall(
      call,
      definitions: data.config.tools,
      mint: data.mintCallId,
    );
    switch (mapping) {
      case InvalidCall(:final reason):
        return fail(AgentRunFailureReason.loopFailed, reason);
      case VerifiedCall(:final call, :final definition):
        step.addToolCall(call, definition: definition, at: at, tokens: tokens);
    }
    return toSelf();
  }

  Transition _recordStepUsage(CompletionUsageReported event) {
    step.shareTokens(
      event.completionTokens,
      reasoningTokens: event.reasoningTokens,
    );
    return recordUsage(event);
  }

  Transition _recordStop(CompletionStopReason reason) {
    step.stop = reason;
    return toSelf();
  }

  @override
  Transition onStreamEnded() {
    final frame = step;
    if (frame.stop == null) {
      return fail(
        AgentRunFailureReason.loopFailed,
        'stream ended without a completion',
      );
    }
    if (!frame.hasCompleteGroup) {
      return fail(
        AgentRunFailureReason.loopFailed,
        'Incomplete tool call group.',
      );
    }
    final entry = frame.toEntry();
    data
      ..append([entry])
      ..admissionFailure = null
      ..step = null;
    if (frame.toolCalls.isNotEmpty) {
      for (final block in entry.toolCallBlocks) {
        output(
          AgentToolCallEmitted(
            timestamp: block.stat.endedAt,
            agent: data.handle,
            entryId: entry.id,
            blockId: block.id,
            toolCall: block.toolCall,
          ),
        );
      }
      output(
        AgentToolsRequested(
          timestamp: stamp,
          agent: data.handle,
          entry: entry,
          toolCalls: frame.toolCalls,
        ),
      );
      return to<AwaitingToolsState>();
    }
    data.report = frame.report;
    return complete();
  }

  @override
  Transition onStreamErrored(Object error) =>
      fail(AgentRunFailureReason.loopFailed, error.toString());
}

final class AwaitingCheckpointState extends ActiveState {
  AwaitingCheckpointState() {
    on<CheckpointAcknowledged>(
      (_) => switch (data.goal) {
        TurnGoal.respond => startStep(opening: false),
        TurnGoal.compact => complete(),
      },
    );
  }
}

final class AwaitingToolsState extends ActiveState {
  AwaitingToolsState() {
    on<ToolResultsSubmitted>((input) {
      data.append(input.entries);
      output(
        AgentUpdated(
          timestamp: stamp,
          agent: data.handle,
          transcript: data.transcript,
        ),
      );
      return startStep(opening: false);
    });
  }
}

final class AwaitingCompactionPromptState extends ActiveState {
  AwaitingCompactionPromptState() {
    onEnter(() {
      final tokensBefore =
          data.admissionFailure?.promptTokens ?? data.usage?.total ?? 0;
      final limit = data.admissionFailure?.effectiveLimit ?? data.contextWindow;
      data.compaction = CompactionFrame(
        tokensBefore: tokensBefore,
        priorSummary: data.transcript.priorSummary,
      );
      output(
        AgentCompactionStarted(
          timestamp: stamp,
          agent: data.handle,
          tokensBefore: tokensBefore,
          compactAt: (limit * data.config.compactionRatio).floor(),
          contextSize: limit,
        ),
      );
      output(AgentNeedsCompactionPrompt(timestamp: stamp, agent: data.handle));
    });
    on<CompactionPromptSubmitted>((input) {
      final frame = data.compaction!..content = input.content;
      final prefill = input.content.prefill;
      if (prefill.isNotEmpty) {
        frame.summary.write(prefill);
        output(
          AgentSummaryDelta(
            timestamp: stamp,
            agent: data.handle,
            text: prefill,
          ),
        );
      }
      return to<SummarizingState>();
    });
  }
}

final class SummarizingState extends ReceivingState {
  SummarizingState() {
    onEnter(() => requestCompletion(summaryRequest()));
  }

  static const _noSummary = '[no summary produced]';

  CompactionFrame get frame => data.compaction!;

  @override
  Transition onEvent(CompletionEvent event) => switch (event) {
    CompletionPrefillProgressed() => reportPrefill(event),
    CompletionTextDelta(:final text) => _summaryDelta(text),
    CompletionReasoningDelta(:final text) => _summaryReasoningDelta(text),
    CompletionToolCallStarted() || CompletionToolCallEmitted() => toSelf(),
    CompletionUsageReported() => _recordSummaryUsage(event),
    CompletionFinished() => _recordFinished(),
    CompletionFailed(:final failure) => failCompaction(
      '${failure.kind.name}: ${failure.message}',
    ),
  };

  Transition _summaryDelta(String text) {
    if (text.isEmpty) return toSelf();
    frame.summary.write(text);
    output(AgentSummaryDelta(timestamp: stamp, agent: data.handle, text: text));
    return toSelf();
  }

  Transition _summaryReasoningDelta(String text) {
    if (text.isEmpty) return toSelf();
    output(
      AgentSummaryReasoningDelta(
        timestamp: stamp,
        agent: data.handle,
        text: text,
      ),
    );
    return toSelf();
  }

  Transition _recordSummaryUsage(CompletionUsageReported event) {
    frame.summaryUsage = AgentUsage(
      promptTokens: event.promptTokens,
      completionTokens: event.completionTokens,
    );
    reportSpend(event);
    return toSelf();
  }

  Transition _recordFinished() {
    frame.finished = true;
    return toSelf();
  }

  @override
  Transition onStreamEnded() {
    if (!frame.finished) {
      return failCompaction('summary stream ended without a completion');
    }
    return _fold();
  }

  @override
  Transition onStreamErrored(Object error) => failCompaction(error.toString());

  Transition _fold() {
    final summary = _finalSummary();
    final at = stamp;
    final tokensAfter = frame.summaryUsage?.completionTokens ?? 0;
    final usage = AgentUsage(promptTokens: tokensAfter, completionTokens: 0);
    final id = TranscriptEntryId.v7();
    data
      ..append([
        TranscriptEntry(
          id: id,
          role: Role.system,
          blocks: [
            TranscriptSummaryBlock(
              id: TranscriptBlockId(id.value),
              tokensBefore: frame.tokensBefore,
              text: summary,
              retainedEntries: data.retainedEntries,
              stat: BlockStat(startedAt: at, endedAt: at),
            ),
          ],
        ),
      ])
      ..usage = usage
      ..compaction = null;
    output(
      AgentCompactionCompleted(
        timestamp: at,
        agent: data.handle,
        outcome: AgentCompactionSucceeded(
          summary: summary,
          tokensAfter: tokensAfter,
        ),
      ),
    );
    output(UsageChanged(usage));
    output(
      AgentUpdated(
        timestamp: at,
        agent: data.handle,
        transcript: data.transcript,
      ),
    );
    final entry = data.transcript.entries.last;
    return checkpoint(entry.id, entry: entry);
  }

  /// The prefill seeds the buffer, so a model that echoes it back is
  /// de-duplicated and one that produced nothing falls back to the prior
  /// summary.
  String _finalSummary() {
    final prefill = frame.content!.prefill;
    var continuation = frame.summary.toString().substring(prefill.length);
    final trimmedPrefill = prefill.trim();
    if (trimmedPrefill.isNotEmpty &&
        continuation.trimLeft().startsWith(trimmedPrefill)) {
      continuation = continuation.trimLeft().substring(trimmedPrefill.length);
    }
    final produced = '$prefill$continuation'.trim();
    if (produced.isEmpty || produced == trimmedPrefill) {
      return frame.priorSummary ?? _noSummary;
    }
    return produced;
  }

  Transition failCompaction(String message) {
    output(
      AgentCompactionCompleted(
        timestamp: stamp,
        agent: data.handle,
        outcome: AgentCompactionFailed(
          reason: 'sampleFailed',
          message: message,
        ),
      ),
    );
    data.compaction = null;
    return fail(AgentRunFailureReason.compactionFailed, message);
  }
}

/// The turn is over; nothing more can happen to it.
sealed class TerminalState extends AgentTurnState {}

final class CompletedState extends TerminalState {}

final class CancelledState extends TerminalState {}

final class FailedState extends TerminalState {}
