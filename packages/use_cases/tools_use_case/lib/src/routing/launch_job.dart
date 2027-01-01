import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/tools_use_case.dart';

enum _Phase { pending, launching, running, finished }

/// The same entry owns authorization, resource acquisition and execution.
@PartOf(ToolsUseCase)
final class LaunchJob implements ProgressJob, StagedJob {
  LaunchJob(this._prepared, {this.registration});
  final ToolRegistration? registration;
  final PreparedInvocation _prepared;
  final _done = Completer<JobOutcome>();
  final _background = Completer<String>();
  final _stop = Completer<void>();
  _Phase _phase = _Phase.pending;
  Job? _active;
  StagedJob? _staged;
  final _progress = StreamController<JobProgress>.broadcast(sync: true);
  StreamSubscription<JobProgress>? _updates;

  @override
  Stream<JobProgress> get progress => _progress.stream;

  @override
  void release() {
    unawaited(
      settled.then((_) {
        _staged?.release();
        _staged = null;
      }),
    );
  }

  Future<Job> _launch() async {
    if (registration case final grant?) {
      await Future.any([grant.resumed, _stop.future]);
      if (_stop.isCompleted || !grant.current) {
        return Job.failed('Launch permission expired.');
      }
    }
    final job = await _prepared.launch();
    if (job is StagedJob) _staged = job;
    if (job is ProgressJob) {
      _updates = job.progress.listen(_progress.add);
    }
    return job;
  }

  @override
  JobOutcome? outcome;
  @override
  Future<JobOutcome> get settled => _done.future;
  @override
  Future<String> get inBackground => _background.future;

  @override
  void stop() {
    if (_stop.isCompleted || _phase == _Phase.finished) return;
    _stop.complete();
    _prepared.cancel();
    _active?.stop();
    if (_phase == _Phase.pending) {
      _finish(const JobCanceled('Launch cancelled.'));
    }
  }

  void _finish(JobOutcome result) {
    if (_phase == _Phase.finished) return;
    _phase = _Phase.finished;
    unawaited(_updates?.cancel());
    unawaited(_progress.close());
    outcome = result;
    _done.complete(result);
  }

  Future<void> start({
    required bool exclusive,
    Future<void>? generation,
    GpuScheduler? gpu,
  }) async {
    if (_phase != _Phase.pending) return;
    try {
      if (registration case final grant?) {
        await Future.any([grant.resumed, _stop.future]);
        if (_stop.isCompleted) return;
        if (!grant.current) {
          return _finish(const JobCanceled('Launch permission expired.'));
        }
      }
      final refusal = await _prepared.authorize();
      if (_stop.isCompleted) return;
      if (refusal != null) return _finish(refusal);
      if (exclusive) {
        if (gpu == null) {
          return _finish(const JobFailed('GPU reservations are unavailable.'));
        }
        if (generation != null) await Future.any([generation, _stop.future]);
        if (_stop.isCompleted) return;
      }
      _phase = _Phase.launching;
      final job = exclusive ? gpu!.submit(_launch) : await _launch();
      _active = job;
      _phase = _Phase.running;
      if (_stop.isCompleted) job.stop();
      if (job.outcome case final result?) return _finish(result);
      unawaited(
        job.inBackground.then((value) {
          if (!_stop.isCompleted && _phase == _Phase.running) {
            _background.complete(value);
          }
        }),
      );
      _finish(await job.settled);
    } on Object catch (error) {
      _finish(
        _phase == _Phase.pending
            ? JobFailed('Preparation failed: $error')
            : JobReleaseUnknown('Lost command: $error'),
      );
    }
  }
}
