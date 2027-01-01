import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/src/routing/job_drain.dart';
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
  }) : _requester = requester,
       _responders = responders,
       _reporter = JobReporter(requester: requester, records: records) {
    _settlements = ToolSettlements(
      requester: requester,
      records: records,
      reporter: _reporter,
    );
    _requests = requester.toolRequests.listen(_accept);
    _abandoned = requester.abandonedCalls.listen(_jobs.stop);
  }

  final GpuQueue? gpu;
  final ToolRequester _requester;
  final _pending = <ToolCallRequest, Future<void>>{};
  bool _closing = false;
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

  void _accept(ToolCallRequest request) {
    if (_closing) {
      request.settle(
        ToolCallCanceled(
          callId: request.call.id,
          toolName: request.call.name,
          message: 'Closing session.',
        ),
      );
      return;
    }
    _pending[request] = _fulfil(request).whenComplete(() {
      unawaited(_pending.remove(request));
    });
  }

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
      // Reject before any side effects if the answer cannot fit.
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
    final registration = _requester.claim(request);
    if (registration == null) {
      request.settle(
        ToolCallCanceled(
          callId: request.call.id,
          toolName: request.call.name,
          message: 'Launch permission expired.',
        ),
      );
      return;
    }
    var transferred = false;
    try {
      final invocation = ToolCallInvocation(
        identity: request.identity,
        toolName: request.call.name,
        outputPath: request.outputPath,
        maxOutputChars: request.maxOutputChars,
        arguments: request.call.arguments,
      );
      final exclusive =
          responder is GpuToolResponder && responder.requiresGpu(invocation);
      final prepared = responder is PreparingResponder
          ? responder.prepare(invocation, registration)
          : null;
      final job = LaunchJob(
        identity: request.identity,
        prepared ?? _DirectInvocation(responder, invocation, registration),
        registration: registration,
      );
      final entry = JobEntry(
        call: request.call,
        definition: request.definition,
        identity: request.identity,
        job: job,
        registration: registration,
      );
      if (!_jobs.add(entry)) {
        job.stop();
        request.settle(
          ToolCallFailed(
            callId: request.call.id,
            toolName: request.call.name,
            message: 'This call is already running.',
            elapsedMs: request.elapsedMs,
          ),
        );
        return;
      }
      final progress = job.progress.listen(request.report);
      try {
        unawaited(
          job.start(
            exclusive: exclusive,
            generation: request.generationEnded,
            gpu: gpu,
          ),
        );
        transferred = await _settlements.settle(request, entry);
      } finally {
        await progress.cancel();
        if (!transferred) await job.settled;
        job.release();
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
      if (!transferred) registration.release();
    }
  }

  Set<ToolCallIdentity> get unresolved => {
    for (final request in _pending.keys) request.identity,
    ..._jobs.unknown,
    ..._reporter.outstanding,
  };

  void freeze() {
    if (_closing) return;
    _closing = true;
    _jobs.stopAll();
  }

  Future<JobDrain> drain() async {
    freeze();
    await gpu?.close();
    await Future.wait(_pending.values.toList());
    await _reporter.drain();
    final left = unresolved;
    return left.isEmpty ? const JobsDrained() : JobsUnresolved(left);
  }

  /// Stops every job the router holds — pending-call and in background alike.
  void stopAllJobs() => _jobs.stopAll();

  /// Stops the one background [job].
  JobStopResult stopJob(JobRunningInBackground job) =>
      _jobs.stopCall(job.identity);

  /// Stops the background jobs of [agentId].
  JobStopResult stopJobsOf(String agentId) {
    final held = _reporter.held.value[agentId] ?? const [];
    for (final entry in held) {
      entry.job.stop();
    }
    return held.isEmpty ? const NoJobsRunning() : const JobsStopping();
  }

  Future<void> dispose() async {
    freeze();
    await _requests.cancel();
    await _abandoned.cancel();
    await gpu?.close();
    await _jobs.dispose();
    await _reporter.dispose();
  }
}

@PartOf(ToolsUseCase)
final class _DirectInvocation implements PreparedInvocation {
  _DirectInvocation(this.responder, this.invocation, this.dispatch);
  final ToolDispatch dispatch;

  final ToolResponder responder;
  final ToolCallInvocation invocation;

  @override
  Future<JobFailed?> authorize() async => null;

  @override
  void cancel() {}

  @override
  Future<Job> launch() => responder.respond(invocation, dispatch);
}
