import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/models/local_model.dart';
import 'package:local_models_repository/src/models/model_download.dart';
import 'package:local_models_repository/src/models/model_source.dart';
import 'package:local_models_repository/src/models/preferences.dart';
import 'package:local_models_repository/src/models/projector_match.dart';
import 'package:local_models_repository/src/models/repo_resolution.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

@model
enum DownloadStanding { installed, queued, available }

/// Everything in the local model library, in the sections the Installed pane
/// shows. Within a model section, runnable models come first by name, then
/// the ones bestie cannot run.
@model
final class ModelLibrary {
  const ModelLibrary({
    this.downloading = const [],
    this.needsAttention = const [],
    this.models = const [],
    this.pairings = const {},
    this.projectors = const [],
    this.scanning = false,
    this.status = const LibraryLoading(),
    this.downloadsStatus = const DownloadsStarting(),
  });

  /// Before anything is known, so nothing reads as empty yet.
  static const loading = ModelLibrary();

  /// Queued, transferring, verifying or just installed, in queue order.
  final List<ModelDownload> downloading;

  /// Paused, failed or unlisted, waiting on the user.
  final List<ModelDownload> needsAttention;

  final List<LocalModel> models;
  final List<LocalProjector> projectors;
  final Map<String, ProjectorResolution> pairings;
  ProjectorResolution? projectorOf(String id) => pairings[id];
  ModelIndexEntry? entryOf(LocalModel model) {
    final entry = model.indexEntry;
    if (entry == null || !entry.profileId.supportsImagePrompts) return entry;
    final pairing = projectorOf(model.id);
    return switch (pairing) {
      ProjectorResolution(active: final projector?) => entry.copyWith(
        projector: IndexedProjector(id: projector.id, file: projector.file),
      ),
      ProjectorResolution(selection: SelectedProjector(:final id)) =>
        entry.copyWith(unavailableProjectorId: id),
      _ => entry,
    };
  }

  Iterable<LocalModel> usingProjector(String id) =>
      models.where((model) => projectorOf(model.id)?.active?.id == id);

  Iterable<LocalGguf> get assets => [...models, ...projectors];

  LocalGguf? assetById(String id) =>
      assets.where((a) => a.id == id).firstOrNull;

  Iterable<LocalModel> get downloaded =>
      models.where((m) => m.source is DownloadedSource);
  Iterable<LocalModel> get inFolders =>
      models.where((m) => m.source is! DownloadedSource);

  /// Whether a scan is under way, so the lists may be about to change.
  final bool scanning;

  final LibraryStatus status;

  final DownloadsStatus downloadsStatus;

  int additionalBytes(Iterable<RepoDownload> downloads) => downloads.fold(
    0,
    (total, item) =>
        total +
        (standingOf(item.downloadId) == DownloadStanding.available
            ? item.sizeBytes
            : 0),
  );

  DownloadStanding standingOf(String id) {
    if (assets.any(
      (model) => switch (model.source) {
        DownloadedSource(:final downloadId) => downloadId == id,
        _ => false,
      },
    )) {
      return DownloadStanding.installed;
    }
    if ([...downloading, ...needsAttention].any((item) => item.id == id)) {
      return DownloadStanding.queued;
    }
    return DownloadStanding.available;
  }

  bool get isEmpty =>
      downloading.isEmpty &&
      needsAttention.isEmpty &&
      models.isEmpty &&
      projectors.isEmpty;

  Iterable<ValidModel> get runnable =>
      models.whereType<ValidModel>().where((model) => model.profile != null);

  LocalModel? modelById(String id) =>
      models.where((model) => model.id == id).firstOrNull;
}

/// How far the library's model lists can be trusted.
@model
sealed class LibraryStatus {
  const LibraryStatus();
}

/// No scan has finished yet.
@model
final class LibraryLoading extends LibraryStatus {
  const LibraryLoading();
}

/// The lists are what the latest scan found.
@model
final class LibraryReady extends LibraryStatus {
  const LibraryReady();
}

/// The latest scan failed; the lists are what an earlier one found, if any
/// did.
@model
final class LibraryScanFailed extends LibraryStatus {
  const LibraryScanFailed(this.error);

  final String error;
}

/// Whether this window can download, and what it needs the user to know
/// about the download ledger.
@model
sealed class DownloadsStatus {
  const DownloadsStatus();

  /// Whether downloads may start, stop or be deleted from this window.
  bool get writable => true;
}

/// The ledger has not been read yet.
@model
final class DownloadsStarting extends DownloadsStatus {
  const DownloadsStarting();

  @override
  bool get writable => false;
}

@model
final class DownloadsReady extends DownloadsStatus {
  const DownloadsReady();
}

/// Another bestie window runs downloads; this one shows the library without
/// changing it.
@model
final class DownloadsManagedElsewhere extends DownloadsStatus {
  const DownloadsManagedElsewhere();

  @override
  bool get writable => false;
}

/// The ledger was corrupt and was moved to [movedTo]; downloads it listed
/// are forgotten, and their files show as untracked.
@model
final class DownloadsLedgerSetAside extends DownloadsStatus {
  const DownloadsLedgerSetAside({required this.reason, required this.movedTo});

  final String reason;

  final String movedTo;
}

/// The ledger could not be read, so nothing is written over it and nothing
/// downloads until it can be.
@model
final class DownloadsLedgerUnreadable extends DownloadsStatus {
  const DownloadsLedgerUnreadable(this.reason);

  final String reason;

  @override
  bool get writable => false;
}

/// Downloads run, but the ledger could not be saved; a restart would lose
/// what changed since the last save. Saving is retried.
@model
final class DownloadsLedgerNotSaved extends DownloadsStatus {
  const DownloadsLedgerNotSaved(this.reason);

  final String reason;
}
