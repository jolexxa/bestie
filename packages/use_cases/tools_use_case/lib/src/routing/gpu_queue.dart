import 'dart:async';
import 'dart:collection';

import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/src/tools_use_case.dart';

@PartOf(ToolsUseCase)
abstract interface class GpuLaunch {
  ToolCallIdentity get identity;
  Future<Job> launch();
}

/// Serializes GPU users across all agents. A foreground response waits for
/// the entire batch so a follow-up cannot race a still-running sibling.
@PartOf(ToolsUseCase)
abstract interface class GpuScheduler {
  Job submit(GpuLaunch start);
  Future<void> close();
}

@PartOf(ToolsUseCase)
final class GpuQueue implements GpuScheduler {
  GpuQueue(this._server, this._platform);
  final BuiltInServerRepository _server;
  final OSPlatformRepository _platform;
  final _waiting = Queue<_GpuJob>();
  Future<void>? _running;
  bool _closed = false;

  @override
  Job submit(GpuLaunch start) {
    if (_closed) return Job.failed('GPU queue closed.');
    final job = _GpuJob(start);
    _waiting.add(job);
    _running ??= _drain();
    return job;
  }

  Future<void> _drain() async {
    // Allow calls released by the same generation to join the queue.
    await Future<void>.value();
    while (_waiting.isNotEmpty) {
      if (_waiting.first.stopped) {
        _waiting.removeFirst().cancel();
        continue;
      }
      final GpuAccess access;
      try {
        final info = _platform.readSystemInfo();
        final bytes =
            info.availableRamBytes - (info.totalRamBytes * 0.15).ceil();
        access = await _server.reserveGpu(maxSnapshotBytes: bytes);
      } on Object catch (error) {
        _reject('Could not reserve GPU: $error');
        break;
      }
      if (access is GpuUnavailable) {
        _reject(access.message);
        break;
      }
      final batch = <_GpuJob>[];
      while (_waiting.isNotEmpty) {
        final job = _waiting.removeFirst();
        batch.add(job);
        await job.run(_server, access as GpuAcquired);
        if (!job.released) break;
      }
      final confirmed = batch.every((job) => job.released);
      final release = await _server
          .returnGpu(access as GpuAcquired, confirmed: confirmed)
          .onError((error, _) => GpuReleaseFailed('$error'));
      for (final job in batch) {
        job.finish(release, confirmed: confirmed);
      }
      if (release is GpuReleaseFailed) {
        _closed = true;
        _reject(release.message);
        break;
      }
    }
    _running = null;
  }

  void _reject(String reason) {
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().reject(reason);
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    _reject('GPU queue closed.');
    await _running;
  }
}

@PartOf(ToolsUseCase)
final class _GpuJob implements Job {
  _GpuJob(this._start);
  final GpuLaunch _start;
  final _done = Completer<JobOutcome>();
  Job? _active;
  bool stopped = false;
  late JobOutcome _result;
  bool get released => _result is! JobReleaseUnknown;

  @override
  final Future<String> inBackground = Completer<String>().future;
  @override
  Future<JobOutcome> get settled => _done.future;
  @override
  JobOutcome? outcome;

  @override
  void stop() {
    if (stopped) return;
    stopped = true;
    _active?.stop();
  }

  Future<void> run(
    BuiltInServerRepository server,
    GpuAcquired reservation,
  ) async {
    if (stopped) {
      _result = const JobCanceled('GPU job cancelled.');
      return;
    }
    final identity = _start.identity;
    if (!await server.bindGpuCall(reservation, identity)) {
      _result = const JobReleaseUnknown('Could not confirm GPU reservation.');
      return;
    }
    try {
      if (stopped) {
        _result = const JobCanceled('GPU job cancelled.');
      } else {
        final job = _active = await _start.launch();
        if (stopped) job.stop();
        _result = await job.settled;
      }
    } on Object catch (error) {
      _result = JobReleaseUnknown('Lost GPU job: $error');
    } finally {
      _active = null;
    }
    if (released && !await server.releaseGpuCall(reservation, identity)) {
      _result = const JobReleaseUnknown('Could not confirm GPU release.');
    }
  }

  // The server already holds the call on disk before launch. Loss of
  // contact stops the batch, but recovery outlives this conversation.
  void finish(GpuRelease release, {required bool confirmed}) {
    if (release is GpuReleased || !confirmed && released) {
      _complete(_result);
      return;
    }
    final reason = (release as GpuReleaseFailed).message;
    final message =
        'GPU recovery required. $reason '
        'Verify the outcome before retrying. Run bestie gpu recover.';
    _complete(released ? JobFailed(message) : JobOutcomeUnknown(message));
  }

  void reject(String reason) => _complete(JobFailed(reason));
  void cancel() => _complete(const JobCanceled('GPU job cancelled.'));
  void _complete(JobOutcome result) {
    outcome = result;
    _done.complete(result);
  }
}
