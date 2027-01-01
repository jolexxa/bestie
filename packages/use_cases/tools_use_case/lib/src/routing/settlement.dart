import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/src/routing/job_manager.dart';
import 'package:tools_use_case/src/routing/job_reporter.dart';
import 'package:tools_use_case/src/tools_use_case.dart';

/// The first thing a settlement observes for one call.
sealed class _Signal {}

final class _Outcome extends _Signal {
  _Outcome(this.outcome);
  final JobOutcome outcome;
}

final class _Handoff extends _Signal {
  _Handoff(this.handoff);
  final String handoff;
}

final class _RequestLost extends _Signal {}

/// Reads the job, writes the response — the only writer of terminal
/// responses.
@PartOf(ToolsUseCase)
final class ToolSettlements {
  ToolSettlements({
    required ToolRequester requester,
    required JobReporter reporter,
    required ToolRecordIndex records,
  }) : _requester = requester,
       _reporter = reporter,
       _records = records;

  final ToolRequester _requester;
  final JobReporter _reporter;
  final ToolRecordIndex _records;

  /// Settles [request] from [entry]'s job: a foreground outcome becomes the
  /// terminal response, a handoff becomes [ToolCallInBackground] and hands
  /// the entry to the reporter, and a request settled from the other side
  /// stops the job.
  Future<bool> settle(
    ToolCallRequest request,
    JobEntry entry,
    ToolRegistration registration,
  ) async {
    switch (await _first(entry.job, until: request.response)) {
      case _Outcome(:final outcome):
        var response = _bounded(request, _terminal(request, outcome));
        if (outcome is ImageJobSucceeded && response is ToolCallSucceeded) {
          response = await _withSnapshot(request, outcome);
        }
        final bytes =
            request.call.name == 'bash' ||
                response.contribution is RecordContribution
            ? await _records.extent(request.identity)
            : null;
        if (request.settle(response, readableBytes: bytes)) {
          _records.settled(request, response);
        }
      case _Handoff(:final handoff):
        final response = _bounded(
          request,
          ToolCallInBackground(
            callId: request.call.id,
            toolName: request.call.name,
            content: handoff,
            elapsedMs: request.elapsedMs,
          ),
        );
        final bytes = request.call.name == 'bash'
            ? await _records.extent(request.identity)
            : null;
        if (request.settle(response, readableBytes: bytes) &&
            response is ToolCallInBackground) {
          _reporter.watch(entry, registration: registration);
          return true;
        } else {
          entry.job.stop();
        }
      case _RequestLost():
        entry.job.stop();
    }
    return false;
  }

  Future<ToolCallResponse> _withSnapshot(
    ToolCallRequest request,
    ImageJobSucceeded outcome,
  ) async {
    final result = await _requester.acceptImage(request, outcome.image);
    return switch (result) {
      ImageSaved(:final reference) => ToolCallSucceeded.withImages(
        callId: request.call.id,
        toolName: request.call.name,
        elapsedMs: request.elapsedMs,
        content: outcome.content,
        images: [reference],
      ),
      ImageSaveFailed(:final message) => ToolCallFailed(
        callId: request.call.id,
        toolName: request.call.name,
        elapsedMs: request.elapsedMs,
        message: message,
      ),
      ImageRequestExpired() => ToolCallCanceled(
        callId: request.call.id,
        toolName: request.call.name,
        elapsedMs: request.elapsedMs,
        message: 'Image request expired.',
      ),
    };
  }

  /// [response], or a failure in its place when it would put more into the
  /// conversation than the call was allowed.
  ToolCallResponse _bounded(
    ToolCallRequest request,
    ToolCallResponse response,
  ) {
    final length = response.modelText.length;
    if (length <= request.maxOutputChars) return response;
    return ToolCallFailed(
      callId: request.call.id,
      toolName: request.call.name,
      message:
          'Output was $length characters, over the '
          '${request.maxOutputChars} allowed. Request less at a time.',
      contribution: response.contribution,
      elapsedMs: request.elapsedMs,
    );
  }

  Future<_Signal> _first(Job job, {required Future<Object?> until}) =>
      Future.any<_Signal>([
        job.settled.then(_Outcome.new),
        job.inBackground.then(_Handoff.new),
        until.then((_) => _RequestLost()),
      ]);

  ToolCallResponse _terminal(ToolCallRequest request, JobOutcome outcome) =>
      switch (outcome) {
        JobSucceeded(:final content, :final contribution) => ToolCallSucceeded(
          callId: request.call.id,
          toolName: request.call.name,
          content: content,
          contribution: contribution,
          elapsedMs: request.elapsedMs,
        ),
        JobFailed(:final message, :final content, :final contribution) =>
          ToolCallFailed(
            callId: request.call.id,
            toolName: request.call.name,
            message: message,
            content: content,
            contribution: contribution,
            elapsedMs: request.elapsedMs,
          ),
      };
}
