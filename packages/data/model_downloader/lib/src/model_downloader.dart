import 'dart:async';
import 'dart:math' as math;

import 'package:cancellation/cancellation.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:file_verification/file_verification.dart';
import 'package:intentions/intentions.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:meta/meta.dart';
import 'package:model_downloader/src/chunked_file_downloader.dart';
import 'package:model_downloader/src/download_command_handler.dart';
import 'package:model_downloader/src/download_failure.dart';
import 'package:model_downloader/src/download_job.dart';
import 'package:model_downloader/src/download_progress.dart';
import 'package:model_downloader/src/download_result.dart';
import 'package:model_downloader/src/transfer_progress.dart';

/// Downloads model files, each job on its own background isolate so socket
/// and disk work never competes with the UI isolate.
///
/// Partial files survive cancellation and failure; starting the same job
/// again resumes where it stopped.
@dataSource
class ModelDownloader {
  ModelDownloader({
    IsolateSpawner isolateSpawner = const DartIsolateSpawner(),
    Clock clock = const Clock(),
    @visibleForTesting
    IsolateCommandHandler<DownloadJob, DownloadResult>? commandHandler,
  }) : _isolateSpawner = isolateSpawner,
       _clock = clock,
       _commandHandler = commandHandler;

  final IsolateSpawner _isolateSpawner;
  final Clock _clock;
  final IsolateCommandHandler<DownloadJob, DownloadResult>? _commandHandler;

  DownloadAccess? _access;
  void configureAccess({required String origin, String? token}) {
    _access = DownloadAccess(origin, token);
  }

  /// Valid durable ranges only, excluding any unverified final files.
  static int partialBytes(FileSystem fs, String target, DownloadFile file) =>
      ChunkedFileDownloader.partialBytes(fs, target, file);

  static void forgetVerification(FileSystem fs, DownloadJob job) {
    final verifier = FileVerifier(job.checksums);
    for (final file in job.files) {
      verifier.forget(fs.file(fs.path.join(job.directory, file.relativePath)));
    }
  }

  DownloadRun start(DownloadJob job) {
    final snapshot = DownloadJob(
      directory: job.directory,
      verificationRoot: job.verificationRoot,
      files: job.files,
      access: job.access ?? _access,
    );
    final progress = StreamController<DownloadProgress>();
    final cancel = CancellationTokenSource();
    final hashes = FileHashRequests(cancellation: cancel.token);
    return DownloadRun._(
      progress: progress.stream,
      result: _run(snapshot, progress, hashes.client, cancel.token)
          .whenComplete(() {
            cancel.cancel();
            hashes.close();
            unawaited(progress.close());
          }),
      hashRequests: hashes.events,
      cancel: cancel,
    );
  }

  Future<DownloadResult> _run(
    DownloadJob job,
    StreamController<DownloadProgress> progress,
    FileHasher hasher,
    CancellationToken cancellation,
  ) async {
    final spawn = await IsolateWorker.spawn<DownloadJob, DownloadResult>(
      commandHandler:
          _commandHandler ?? DownloadCommandHandler(hasher: hasher).call,
      isolateSpawner: _isolateSpawner,
      debugName: 'model-download',
    );
    return switch (spawn) {
      IsolateSpawnFailed(:final message) => DownloadFailed(
        DownloadWorkerError(message),
      ),
      IsolateSpawnSucceeded(:final worker) => await _transfer(
        worker,
        job,
        progress,
        cancellation.cancelled,
      ),
    };
  }

  Future<DownloadResult> _transfer(
    IsolateWorker<DownloadJob, DownloadResult> worker,
    DownloadJob job,
    StreamController<DownloadProgress> progress,
    Future<void> cancelRequested,
  ) async {
    final speed = _SpeedMeter(_clock);
    final subscription = worker.events.cast<TransferProgress>().listen(
      (transfer) => progress.add(
        DownloadProgress(
          phase: transfer.phase,
          verifiedBytes: transfer.verifiedBytes,
          receivedBytes: transfer.receivedBytes,
          totalBytes: job.totalBytes,
          speedBytesPerSecond: speed.measure(transfer.transferredBytes),
        ),
      ),
    );
    final run = worker.sendCancellable(job);
    unawaited(cancelRequested.then((_) => run.cancel()));
    final result = await run.result;
    await subscription.cancel();
    await worker.close();
    return switch (result) {
      IsolateSucceeded(:final value) => value,
      IsolateFailed(:final message) => DownloadFailed(
        DownloadWorkerError(message),
      ),
    };
  }
}

/// A download in flight: progress while it runs, then exactly one result.
@model
interface class DownloadRun {
  DownloadRun._({
    required this.progress,
    required this.result,
    required this.hashRequests,
    required CancellationTokenSource cancel,
  }) : _cancel = cancel;

  /// Job-wide progress. Closes when [result] completes.
  final Stream<DownloadProgress> progress;

  final Future<DownloadResult> result;

  final CancellationTokenSource _cancel;

  /// The owner must answer each verification request once.
  final Stream<FileHashRequest> hashRequests;

  /// Asks the download to stop. It settles as [DownloadCancelled] unless it
  /// finishes first.
  void cancel() => _cancel.cancel();
}

/// Average speed of the bytes this attempt transferred since it started.
class _SpeedMeter {
  _SpeedMeter(this._clock) : _startedAt = _clock.now();

  final Clock _clock;
  final DateTime _startedAt;

  double? measure(int transferredBytes) {
    final elapsed = _clock.now().difference(_startedAt).inMicroseconds;
    if (elapsed <= 0) return null;
    return math.max(0, transferredBytes) *
        Duration.microsecondsPerSecond /
        elapsed;
  }
}
