import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/src/routing/job_manager.dart';
import 'package:tools_use_case/src/routing/job_reporter.dart';
import 'package:tools_use_case/src/routing/job_stop_result.dart';
import 'package:tools_use_case/src/routing/launch_job.dart';
import 'package:tools_use_case/src/routing/settlement.dart';
import 'package:tools_use_case/src/tools_use_case.dart';

/// Owns the call-to-job lifecycle for every tool an agent may invoke.
@PartOf(ToolsUseCase)
final class ToolRouter {
  ToolRouter({
    required ToolRequester requester,
    required Map<String, ToolResponder> responders,
    required ToolRecordIndex records,
    this.gpu,
  }) : _responders = responders,
       _reporter = JobReporter(requester: requester) {
    _settlements = ToolSettlements(
      requester: requester,
      records: records,
      reporter: _reporter,
    );
    _requests = requester.toolRequests.listen(_fulfil);
    _abandoned = requester.abandonedCalls.listen(_jobs.stop);
  }

  final GpuQueue? gpu;
  final Map<String, ToolResponder> _responders;
  final JobManager _jobs = JobManager();
  final JobReporter _reporter;
  late final ToolSettlements _settlements;
  late final StreamSubscription<ToolCallRequest> _requests;
  late final StreamSubscription<ToolCallsAbandoned> _abandoned;

  Stream<List<JobEntry>> get jobs => _jobs.jobs;

  /// The jobs held right now, for a reader arriving after the last change.
  List<JobEntry> get entries => _jobs.entries;

  /// The background jobs still running, by the agent whose calls they were.
  ValueStream<Map<String, List<JobEntry>>> get held => _reporter.held;

  Future<void> _fulfil(ToolCallRequest request) async {
    if (request.isSettled) return;
    final responder = _responders[request.call.name];
    if (responder == null) {
      request.settle(
        ToolCallFailed(
          callId: request.call.id,
          toolName: request.call.name,
          message: 'No such tool: ${request.call.name}.',
          elapsedMs: request.elapsedMs,
        ),
      );
      return;
    }
    if (request.maxOutputChars <= 0) {
      // Refused before the responder runs: a tool with side effects must not
      // do work whose answer has nowhere to go.
      request.settle(
        ToolCallFailed(
          callId: request.call.id,
          toolName: request.call.name,
          message:
              'No context left to answer this call. '
              'Continue after the conversation is compacted.',
          elapsedMs: request.elapsedMs,
        ),
      );
      return;
    }
    StagedJob? staged;
    try {
      final invocation = ToolCallInvocation(
        conversationId: request.conversationId,
        agentId: request.agentId,
        callId: request.call.id,
        toolName: request.call.name,
        outputPath: request.outputPath,
        maxOutputChars: request.maxOutputChars,
        arguments: coerceArguments(
          request.definition,
          request.call.arguments,
        ),
      );
      final Job job;
      final prepared = responder is PreparingResponder
          ? responder.prepare(invocation)
          : null;
      if (prepared != null) {
        job = LaunchJob(prepared);
      } else if (responder is GpuToolResponder &&
          responder.requiresGpu(invocation)) {
        await request.generationEnded;
        if (request.isSettled) return;
        job =
            gpu?.submit(() => responder.respond(invocation)) ??
            Job.failed('GPU reservations are unavailable.');
      } else {
        job = await responder.respond(invocation);
      }
      if (job is StagedJob) staged = job;
      if (request.isSettled) {
        job.stop();
        return;
      }
      final entry = JobEntry(
        call: request.call,
        definition: request.definition,
        conversationId: request.conversationId,
        agentId: request.agentId,
        job: job,
      );
      if (job.outcome == null) _jobs.add(entry);
      if (job is LaunchJob) {
        unawaited(
          job.start(
            exclusive:
                responder is GpuToolResponder &&
                responder.requiresGpu(invocation),
            generation: request.generationEnded,
            gpu: gpu,
          ),
        );
      }
      final progress = job is ProgressJob
          ? job.progress.listen(request.report)
          : null;
      try {
        await _settlements.settle(request, entry);
      } finally {
        await progress?.cancel();
      }
    } on Object catch (error) {
      request.settle(
        ToolCallFailed(
          callId: request.call.id,
          toolName: request.call.name,
          message: '${error.runtimeType}: $error',
          elapsedMs: request.elapsedMs,
        ),
      );
    } finally {
      staged?.release();
    }
  }

  /// Stops every job the router holds — pending-call and in background alike.
  void stopAllJobs() => _jobs.stopAll();

  /// Stops the one background [job].
  JobStopResult stopJob(JobRunningInBackground job) => _jobs.stopCall(
    conversationId: job.conversationId,
    agentId: job.agentId,
    callId: job.callId,
  );

  /// Stops the background jobs of [agentId].
  JobStopResult stopJobsOf(String agentId) {
    final held = _reporter.held.value[agentId] ?? const [];
    for (final entry in held) {
      entry.job.stop();
    }
    return held.isEmpty ? const NoJobsRunning() : const JobsStopping();
  }

  Future<void> dispose() async {
    await _requests.cancel();
    await _abandoned.cancel();
    _jobs.stopAll();
    await gpu?.close();
    await _jobs.dispose();
    await _reporter.dispose();
  }
}
