import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/models/library_results.dart';
import 'package:local_models_repository/src/models/model_download.dart';
import 'package:local_models_repository/src/models/model_library.dart';
import 'package:local_models_repository/src/models/model_source.dart';

/// The model library follows verified provenance without owning transfers.
@model
final class ModelDownloads {
  final _loaded = Completer<LedgerRestoreResult>();
  final _changes = StreamController<DownloadQueueChange>.broadcast(sync: true);
  final _listings = StreamController<ModelListing>.broadcast(sync: true);

  Future<LedgerRestoreResult> get loaded => _loaded.future;
  Stream<DownloadQueueChange> get changes => _changes.stream;
  Stream<ModelListing> get listings => _listings.stream;
  ModelDownloadSnapshot get current => _current;
  ModelDownloadSnapshot _current = const ModelDownloadSnapshot();

  void initialized(LedgerRestoreResult result) {
    if (!_loaded.isCompleted) _loaded.complete(result);
  }

  void publish(ModelDownloadSnapshot snapshot, DownloadQueueChange change) {
    _current = snapshot;
    _changes.add(change);
  }

  void listed(ModelListing listing) => _listings.add(listing);

  Future<void> dispose() async {
    await _changes.close();
    await _listings.close();
  }
}

@model
final class ModelDownloadSnapshot {
  const ModelDownloadSnapshot({
    this.status = const DownloadsStarting(),
    this.downloads = const [],
    this.queuedPaths = const {},
    this.downloadedSources = const {},
  });
  final DownloadsStatus status;
  final List<ModelDownload> downloads;
  final Set<String> queuedPaths;
  final Map<String, DownloadedSource> downloadedSources;
}

@model
sealed class ModelListing {
  const ModelListing();
}

@model
final class ModelsListed extends ModelListing {
  const ModelsListed(this.paths);
  final Set<String> paths;
}

@model
final class ModelListingFailed extends ModelListing {
  const ModelListingFailed(this.reason);
  final String reason;
}

@model
sealed class DownloadQueueChange {
  const DownloadQueueChange();
}

/// A download moved, made progress, joined or left the queue, or the
/// downloads status changed.
@model
final class DownloadsUpdated extends DownloadQueueChange {
  const DownloadsUpdated();
}

/// A download is verified and on disk; it stays in the queue until a scan
/// lists its model, so its files are never shown twice or not at all.
@model
final class DownloadFinished extends DownloadQueueChange {
  const DownloadFinished(this.downloadId);

  final String downloadId;
}
