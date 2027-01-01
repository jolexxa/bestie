import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/routing/gpu_queue.dart';
import 'package:tools_use_case/tools_use_case.dart';

sealed class _Phase {}

enum _Pending implements _Phase { created, preparing, launching }

final class _Running implements _Phase {
  const _Running(this.job);
  final Job job;
}

final class _Finished implements _Phase {
  const _Finished(this.outcome);
  final JobOutcome outcome;
}

/// The same entry owns authorization, resource acquisition and execution.
@PartOf(ToolsUseCase)
final class LaunchJob implements ProgressJob, StagedJob, GpuLaunch {
  LaunchJob(
    this._prepared, {
    required this.identity,
    required this.registration,
  });
  @override
  final ToolCallIdentity identity;
  final ToolRegistration registration;
  final PreparedInvocation _prepared;
  final _done = Completer<JobOutcome>();
  final _background = Completer<String>();
  final _stop = Completer<void>();
  _Phase _phase = _Pending.created;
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

  @override
  Future<Job> launch() async {
    await Future.any([registration.resumed, _stop.future]);
    if (_stop.isCompleted || !registration.current) {
      return Job.failed('Launch permission expired.');
    }
    final job = await _prepared.launch();
    if (job is StagedJob) _staged = job;
    if (job is ProgressJob) {
      _updates = job.progress.listen(_progress.add);
    }
    return job;
  }

  @override
  JobOutcome? get outcome => switch (_phase) {
    _Finished(:final outcome) => outcome,
    _ => null,
  };
  @override
  Future<JobOutcome> get settled => _done.future;
  @override
  Future<String> get inBackground => _background.future;

  @override
  void stop() {
    if (_stop.isCompleted || _phase is _Finished) return;
    _stop.complete();
    _prepared.cancel();
    switch (_phase) {
      case _Running(:final job):
        job.stop();
      case _Pending.created || _Pending.preparing:
        _finish(const JobCanceled('Launch cancelled.'));
      case _Pending.launching || _Finished():
        break;
    }
  }

  void _finish(JobOutcome result) {
    if (_phase is _Finished) return;
    _phase = _Finished(result);
    unawaited(_updates?.cancel());
    unawaited(_progress.close());
    _done.complete(result);
  }

  Future<void> start({
    required bool exclusive,
    Future<void>? generation,
    GpuScheduler? gpu,
  }) async {
    if (_phase != _Pending.created) return;
    _phase = _Pending.preparing;
    try {
      await Future.any([registration.resumed, _stop.future]);
      if (_stop.isCompleted) return;
      if (!registration.current) {
        return _finish(const JobCanceled('Launch permission expired.'));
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
      _phase = _Pending.launching;
      final job = exclusive ? gpu!.submit(this) : await launch();
      _phase = _Running(job);
      if (_stop.isCompleted) job.stop();
      if (job.outcome case final result?) return _finish(result);
      unawaited(
        job.inBackground.then((value) {
          if (!_stop.isCompleted && _phase is _Running) {
            _background.complete(value);
          }
        }),
      );
      _finish(await job.settled);
    } on Object catch (error) {
      _finish(
        _phase == _Pending.preparing
            ? JobFailed('Preparation failed: $error')
            : JobReleaseUnknown('Lost command: $error'),
      );
    }
  }
}
