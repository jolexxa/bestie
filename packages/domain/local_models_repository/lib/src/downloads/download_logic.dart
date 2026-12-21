import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/downloads/download_data.dart';
import 'package:local_models_repository/src/downloads/download_input.dart';
import 'package:local_models_repository/src/downloads/download_output.dart';
import 'package:local_models_repository/src/downloads/model_installer.dart';
import 'package:local_models_repository/src/local_models_repository.dart';
import 'package:local_models_repository/src/models/model_download.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';

// ── Base state ──────────────────────────────────────────────

/// Tracks a download through transfer, verification, optional assembly
/// and publication in the library.
@PartOf(LocalModelsRepository)
sealed class DownloadState extends StateLogic<DownloadState> {
  DownloadData get data => get<DownloadData>();

  ModelDownloader get downloader => get<ModelDownloader>();

  Transition fail(DownloadFailureReason reason) {
    data.failure = reason;
    return to<DownloadFailedState>();
  }

  /// How the ledger records this state.
  DownloadRecordStatus get recordStatus;

  ModelDownloadStatus get status;

  /// Whether it waits for a download slot.
  bool get waiting => false;

  /// Whether it holds a download slot.
  bool get active => false;

  /// Whether every file is on disk and verified.
  bool get finished => false;

  bool get cancellable => false;

  bool get resumable => false;

  /// Why it failed, while it stands failed.
  DownloadFailureReason? get failure => null;

  DownloadRecord get record => data.plan.record.copyWith(
    status: recordStatus,
    receivedBytes: data.receivedBytes,
    failure: failure?.detail,
  );

  ModelDownload get snapshot => ModelDownload(
    id: data.plan.id,
    repo: data.plan.record.repo,
    quant: data.plan.record.quant,
    totalBytes: data.plan.totalBytes,
    status: status,
  );
}

// ── Compound states ─────────────────────────────────────────

/// A transfer is running and holds a download slot until it settles. It
/// owns the run and its progress for as long as it lasts, across every hop
/// between transferring and verifying.
@PartOf(LocalModelsRepository)
sealed class DownloadActiveState extends DownloadState {
  DownloadActiveState() {
    onEnter(() {
      final run = data.run = downloader.start(data.plan.job);
      data.progress = run.progress.listen(null);
      async(run.result)
          .input(DownloadSettled.new)
          .errorInput(
            (error) => DownloadSettled(
              DownloadFailed(DownloadWorkerError('$error')),
            ),
          );
    });
    onExit(() => data.endTransfer());

    on<CancelDownload>((_) {
      data.run?.cancel();
      return toSelf();
    });
    on<DownloadSettled>(
      (input) => switch (input.result) {
        DownloadCompleted() => install(),
        DownloadCancelled() => to<DownloadPausedState>(),
        DownloadChecksumMismatch(:final file) => fail(
          DownloadChecksumFailed(file.relativePath),
        ),
        DownloadFailed(:final reason) => fail(
          DownloadTransferFailed(reason, repo: data.plan.record.repo),
        ),
      },
    );
  }

  @override
  DownloadRecordStatus get recordStatus => DownloadRecordStatus.pending;

  @override
  bool get active => true;

  @override
  bool get cancellable => true;

  /// Sends the run's progress to this state. A state drops the inputs it
  /// sends once it has been left, so each one that is entered takes the
  /// progress over.
  void receiveProgress() => data.progress?.onData(
    (progress) => input(DownloadAdvanced(progress)),
  );

  /// Keeps the received bytes and speed current, reporting every change.
  Transition advance(DownloadProgress progress, Transition next) {
    data
      ..receivedBytes = progress.receivedBytes
      ..speedBytesPerSecond = progress.speedBytesPerSecond;
    output(const DownloadUpdated());
    return next;
  }

  Transition install() {
    data.receivedBytes = data.plan.totalBytes;
    return data.plan.assembly.outputs.isEmpty
        ? to<DownloadInstalledState>()
        : to<DownloadInstallingState>();
  }
}

/// Stopped short of installing; waits for the user to resume it.
@PartOf(LocalModelsRepository)
sealed class DownloadStoppedState extends DownloadState {
  DownloadStoppedState() {
    on<ResumeDownload>((_) => to<DownloadQueuedState>());
  }

  @override
  bool get resumable => true;
}

/// Every file is on disk and verified; the download stays until the
/// library lists its model.
@PartOf(LocalModelsRepository)
sealed class DownloadFinishedState extends DownloadState {
  @override
  DownloadRecordStatus get recordStatus => DownloadRecordStatus.completed;

  @override
  bool get finished => true;

  void noteUnlisted(ListingFailed input) => data.unlisted = input.reason;
}

// ── Concrete states ─────────────────────────────────────────

@PartOf(LocalModelsRepository)
final class DownloadQueuedState extends DownloadState {
  DownloadQueuedState() {
    on<StartDownload>((_) => to<DownloadTransferringState>());
    on<CancelDownload>((_) => to<DownloadPausedState>());
  }

  @override
  DownloadRecordStatus get recordStatus => DownloadRecordStatus.pending;

  @override
  ModelDownloadStatus get status =>
      DownloadQueuedStatus(receivedBytes: data.receivedBytes);

  @override
  bool get waiting => true;

  @override
  bool get cancellable => true;
}

@PartOf(LocalModelsRepository)
final class DownloadTransferringState extends DownloadActiveState {
  DownloadTransferringState() {
    onEnter(receiveProgress);

    on<DownloadAdvanced>(
      (input) => advance(input.progress, switch (input.progress.phase) {
        DownloadPhase.verifying => to<DownloadVerifyingState>(),
        DownloadPhase.downloading => toSelf(),
      }),
    );
  }

  @override
  ModelDownloadStatus get status => DownloadTransferringStatus(
    receivedBytes: data.receivedBytes,
    speedBytesPerSecond: data.speedBytesPerSecond,
  );
}

/// A file is on disk and its checksum is being checked; a split model goes
/// back to transferring for its next file.
@PartOf(LocalModelsRepository)
final class DownloadVerifyingState extends DownloadActiveState {
  DownloadVerifyingState() {
    onEnter(receiveProgress);

    on<DownloadAdvanced>(
      (input) => advance(input.progress, switch (input.progress.phase) {
        DownloadPhase.downloading => to<DownloadTransferringState>(),
        DownloadPhase.verifying => toSelf(),
      }),
    );
  }

  @override
  ModelDownloadStatus get status =>
      DownloadVerifyingStatus(receivedBytes: data.receivedBytes);
}

/// Verified sources are being assembled. Publication holds its slot and
/// cannot be interrupted halfway through writing a shard.
@PartOf(LocalModelsRepository)
final class DownloadInstallingState extends DownloadState {
  DownloadInstallingState() {
    onEnter(() {
      async(get<ModelInstaller>().install(data.plan.assembly))
          .input(InstallationSettled.new)
          .errorInput(
            (error) => InstallationSettled(InstallationFailed('$error')),
          );
    });
    on<InstallationSettled>(
      (input) => switch (input.result) {
        InstallationComplete() => to<DownloadInstalledState>(),
        InstallationFailed(:final message) => fail(
          DownloadInstallationFailed(message),
        ),
      },
    );
  }

  @override
  bool get active => true;

  @override
  DownloadRecordStatus get recordStatus => DownloadRecordStatus.pending;

  @override
  ModelDownloadStatus get status => const DownloadInstallingStatus();
}

@PartOf(LocalModelsRepository)
final class DownloadInstalledState extends DownloadFinishedState {
  DownloadInstalledState() {
    on<ListingFailed>((input) {
      noteUnlisted(input);
      return to<DownloadUnlistedState>();
    });
  }

  @override
  ModelDownloadStatus get status => const DownloadInstalledStatus();
}

@PartOf(LocalModelsRepository)
final class DownloadUnlistedState extends DownloadFinishedState {
  DownloadUnlistedState() {
    on<ListingFailed>((input) {
      noteUnlisted(input);
      output(const DownloadUpdated());
      return toSelf();
    });
  }

  @override
  ModelDownloadStatus get status => DownloadUnlistedStatus(data.unlisted);
}

@PartOf(LocalModelsRepository)
final class DownloadPausedState extends DownloadStoppedState {
  @override
  DownloadRecordStatus get recordStatus => DownloadRecordStatus.paused;

  @override
  ModelDownloadStatus get status =>
      DownloadPausedStatus(receivedBytes: data.receivedBytes);
}

@PartOf(LocalModelsRepository)
final class DownloadFailedState extends DownloadStoppedState {
  @override
  DownloadRecordStatus get recordStatus => DownloadRecordStatus.failed;

  @override
  ModelDownloadStatus get status =>
      DownloadFailedStatus(reason: failure, receivedBytes: data.receivedBytes);

  /// A ledger that recorded the failure without saying why leaves nothing
  /// to tell.
  @override
  DownloadFailureReason get failure =>
      data.failure ?? const DownloadFailedEarlier('');
}

// ── Logic block ─────────────────────────────────────────────

/// One download's lifecycle, picking up where the ledger left it.
@PartOf(LocalModelsRepository)
final class DownloadLogic extends LogicBlock<DownloadState> {
  DownloadLogic({
    required DownloadData data,
    required ModelDownloader downloader,
    required ModelInstaller installer,
  }) {
    set(data);
    set(downloader);
    set(installer);

    set(DownloadQueuedState());
    set(DownloadTransferringState());
    set(DownloadVerifyingState());
    set(DownloadInstallingState());
    set(DownloadInstalledState());
    set(DownloadUnlistedState());
    set(DownloadPausedState());
    set(DownloadFailedState());
  }

  /// Transfers can resume from disk. An installation must finish before
  /// another process can take over its output paths.
  Future<void> shutdown() async {
    if (value is DownloadInstallingState) {
      await task;
    } else {
      input(const CancelDownload());
    }
    dispose();
  }

  @override
  Transition getInitialState() =>
      switch (get<DownloadData>().plan.record.status) {
        DownloadRecordStatus.pending => to<DownloadQueuedState>(),
        DownloadRecordStatus.paused => to<DownloadPausedState>(),
        DownloadRecordStatus.failed => to<DownloadFailedState>(),
        DownloadRecordStatus.completed => to<DownloadInstalledState>(),
      };
}
