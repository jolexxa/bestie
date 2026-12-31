import 'dart:async';

import 'package:asset_download_repository/src/asset_download_repository.dart';
import 'package:asset_download_repository/src/downloads/asset_transfers.dart';
import 'package:asset_download_repository/src/downloads/download_data.dart';
import 'package:asset_download_repository/src/downloads/download_input.dart';
import 'package:asset_download_repository/src/downloads/download_logic.dart';
import 'package:asset_download_repository/src/downloads/download_output.dart';
import 'package:asset_download_repository/src/downloads/download_plan.dart';
import 'package:asset_download_repository/src/downloads/file_removal.dart';
import 'package:asset_download_repository/src/downloads/ledger_writer.dart';
import 'package:asset_download_repository/src/downloads/model_installer.dart';
import 'package:asset_download_repository/src/downloads/ownership.dart';
import 'package:collection/collection.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';

@PartOf(AssetDownloadRepository)
class DownloadQueue {
  DownloadQueue({
    required String modelsDir,
    required AssetTransfers downloader,
    required ModelInstaller installer,
    required LedgerWriter ledger,
    required FileSystem fileSystem,
    required DownloadOwnership ownership,
    required DownloadSlots slots,
  }) : _modelsDir = modelsDir,
       _downloader = downloader,
       _installer = installer,
       _ledger = ledger,
       _ownership = ownership,
       _slots = slots,
       _fileSystem = fileSystem {
    _listings = models.listings.listen(_listed);
    unawaited(_commands.run(_readCompleted));
  }

  static const List<String> _leftovers = DownloadOwnership.leftovers;
  final String _modelsDir;
  final AssetTransfers _downloader;
  final ModelInstaller _installer;
  final LedgerWriter _ledger;
  final FileSystem _fileSystem;
  final DownloadOwnership _ownership;
  final DownloadSlots _slots;
  final _commands = DownloadActions();
  final models = ModelDownloads();
  late final StreamSubscription<ModelListing> _listings;

  final _logics = <String, DownloadLogic>{};
  final _bindings = <String, LogicBlockBinding<DownloadState>>{};
  final _completed = <String, DownloadPlan>{};
  final _running = <String, _Request>{};
  DownloadsStatus _status = const DownloadsStarting();

  DownloadPlanResult _plan(DownloadRecord record) => DownloadPlan.of(
    record,
    modelsDir: _modelsDir,
    paths: _fileSystem.path,
  );

  Future<void> _readCompleted() async {
    final state = switch (await _ledger.store.read()) {
      StoreLoaded(:final value) => LedgerState(records: value.downloads),
      StoreAbsent() => const LedgerState(),
      StoreUnreadable(:final reason) ||
      StoreCorrupt(:final reason) => LedgerState(error: reason),
    };
    models.initialized(_adopt(state));
  }

  Future<LedgerRestoreResult> restore() => _commands.run(_restore);
  Future<LedgerRestoreResult> _restore() async =>
      _adopt(await _ledger.load(migrate: true));

  LedgerRestoreResult _adopt(LedgerState state) {
    final dropped = <DroppedDownload>[];
    _completed.clear();
    for (final id in _logics.keys.toList()) {
      if (!_running.containsKey(id)) _drop(id);
    }
    for (final record in state.records) {
      if (record.kind == DownloadKind.speech ||
          _running.containsKey(record.id)) {
        continue;
      }
      switch (_plan(record)) {
        case DownloadPlanInvalid(:final reason):
          dropped.add(DroppedDownload(downloadId: record.id, reason: reason));
        case DownloadPlanned(:final plan)
            when record.status == DownloadRecordStatus.completed:
          _completed[plan.id] = plan;
        case DownloadPlanned(:final plan):
          _track(
            plan.withRecord(
              record.copyWith(
                receivedBytes: _ownership.savedBytes(plan.job),
              ),
            ),
          );
      }
    }
    final LedgerRestoreResult result;
    if (state.busy) {
      _status = const DownloadsManagedElsewhere();
      result = const LedgerManagedElsewhere();
    } else if (state.error case final reason?) {
      _status = DownloadsLedgerUnreadable(reason);
      result = LedgerUnreadable(reason);
    } else if (state.recovered case final reason?) {
      _status = DownloadsLedgerSetAside(
        reason: reason,
        movedTo: state.movedTo!,
      );
      result = LedgerSetAside(reason, movedTo: state.movedTo!);
    } else {
      _status = const DownloadsReady();
      result = LedgerRestored(dropped: dropped);
    }
    _announce();
    return result;
  }

  Future<DownloadRequestResult> enqueue(DownloadRecord record) =>
      _commands.run(() => _enqueue(record));

  Future<BundleDownloadResult> bundle(
    DownloadRecord model,
    DownloadRecord projector,
  ) => _commands.run(() async {
    final checked = _plan(projector);
    if (checked is DownloadPlanInvalid) {
      return BundleDownloadResult(
        DownloadRejected(projector.id, reason: checked.reason),
      );
    }
    final extra = (checked as DownloadPlanned).plan;
    final result = await _enqueue(model, companion: extra);
    if (result is DownloadAlreadyQueued) {
      return BundleDownloadResult(result, await _enqueue(projector));
    }
    if (result is! DownloadAccepted) return BundleDownloadResult(result);
    return BundleDownloadResult(result, DownloadAccepted(projector.id));
  });

  Future<DownloadRequestResult> _enqueue(
    DownloadRecord record, {
    bool resume = false,
    DownloadPlan? companion,
  }) async {
    if (_running.containsKey(record.id)) {
      return DownloadAlreadyQueued(record.id);
    }
    final checked = _plan(record);
    if (checked is DownloadPlanInvalid) {
      return DownloadRejected(record.id, reason: checked.reason);
    }
    final plan = (checked as DownloadPlanned).plan;
    final plans = [plan, ?companion];
    final lock = await _claim(plans);
    switch (lock) {
      case AssetBusy():
        return DownloadOwnedElsewhere(record.id);
      case AssetLockFailed(:final reason):
        return _unavailable(record.id, reason);
      case AssetClaimed():
        break;
    }
    var owners = 0;
    Future<void> release() async {
      owners--;
      if (owners == 0) await lock.release();
    }

    try {
      final state = await _ledger.load();
      if (state.error case final reason?) {
        return _unavailable(record.id, reason);
      }
      final fresh = <DownloadPlan>[];
      final adopted = <String>{};
      final occupied = <String>{};
      for (final request in plans) {
        final existing = state.find(request.id);
        if (resume) {
          if (existing == null ||
              !_sameFiles(request.record, existing) ||
              existing.status == DownloadRecordStatus.completed) {
            _adopt(state);
            return DownloadAlreadyQueued(request.id);
          }
        } else if (existing != null &&
            (existing.status != DownloadRecordStatus.completed ||
                !_sameFiles(request.record, existing) ||
                request.paths.every(_fileSystem.isFileSync))) {
          _adopt(state);
          if (request == plan) return DownloadAlreadyQueued(request.id);
          continue;
        }
        final owned = <String>{if (existing != null) ...request.paths};
        for (final previous in state.records) {
          if (previous.id == request.id ||
              previous.kind == DownloadKind.speech) {
            continue;
          }
          final prior = _plan(previous);
          if (prior is! DownloadPlanned) continue;
          if (_canAdopt(request, previous)) {
            owned.addAll(prior.plan.paths);
            adopted.add(previous.id);
          } else {
            occupied.addAll(prior.plan.paths);
          }
        }
        for (final path in request.paths) {
          if (!occupied.add(path) ||
              (!owned.contains(path) &&
                  _leftovers.any(
                    (suffix) =>
                        _fileSystem.typeSync(
                          '$path$suffix',
                          followLinks: false,
                        ) !=
                        FileSystemEntityType.notFound,
                  ))) {
            return DownloadTargetOccupied(request.id, path: path);
          }
        }
        fresh.add(
          request.withRecord(
            request.record.copyWith(
              status: DownloadRecordStatus.pending,
              receivedBytes: _ownership.savedBytes(request.job),
              failure: null,
            ),
          ),
        );
      }
      final write = await _ledger.save(
        fresh.first.record,
        forget: adopted,
        additional: [for (final item in fresh.skip(1)) item.record],
      );
      if (write.error case final reason?) {
        return _unavailable(record.id, reason);
      }
      adopted.forEach(_completed.remove);
      _status = const DownloadsReady();
      owners = fresh.length;
      for (final item in fresh) {
        _completed.remove(item.id);
        final logic = _track(item)..input(const ResumeDownload());
        final request = _Request(_slots.request());
        _running[item.id] = request;
        request.done = _execute(logic, request, release);
      }
      _announce();
      return DownloadAccepted(record.id);
    } finally {
      if (owners == 0) await lock.release();
    }
  }

  bool _canAdopt(DownloadPlan plan, DownloadRecord previous) =>
      previous.status == DownloadRecordStatus.completed &&
      previous.repo == plan.record.repo &&
      previous.revision == plan.record.revision &&
      plan.companions.any(
        (file) => file.sha256 != null && previous.files.singleOrNull == file,
      );

  bool _sameFiles(DownloadRecord requested, DownloadRecord stored) =>
      requested.repo == stored.repo &&
      requested.kind == stored.kind &&
      requested.revision == stored.revision &&
      const ListEquality<DownloadRecordFile>().equals(
        requested.files,
        stored.files,
      );

  Future<AssetLockResult> _claim(List<DownloadPlan> plans) => _ownership.claim(
    DownloadJob(
      directory: _modelsDir,
      files: [for (final item in plans) ...item.job.files],
    ),
    destinations: plans.expand((p) => p.paths),
    root: _modelsDir,
    id: plans.first.id,
    models: plans.map((p) => p.record),
  );

  DownloadRequestResult _unavailable(String id, String reason) {
    _status = DownloadsLedgerUnreadable(reason);
    _announce();
    return DownloadsUnavailable(id);
  }

  DownloadLogic _track(DownloadPlan plan) {
    _drop(plan.id);
    final logic = DownloadLogic(
      data: DownloadData(plan),
      downloader: _downloader,
      installer: _installer,
    )..start();
    _logics[plan.id] = logic;
    _bindings[plan.id] = logic.bind()
      ..onState<DownloadState>((_) => _announce())
      ..onOutput<DownloadUpdated>((_) => _announce());
    return logic;
  }

  Future<void> _execute(
    DownloadLogic logic,
    _Request request,
    Future<void> Function() release,
  ) async {
    final id = logic.value.data.plan.id;
    try {
      if (await request.slot.started && logic.value.waiting) {
        logic.input(const StartDownload());
        await logic.task;
      }
      if (!identical(_running[id], request)) return;
      if (logic.value.resumable) {
        final data = logic.value.data;
        data.receivedBytes = _ownership.savedBytes(data.plan.job);
      }
      final state = await _ledger.save(logic.value.record);
      if (state.error case final reason?) {
        _status = DownloadsLedgerNotSaved(reason);
      }
    } finally {
      _slots.finish(request.slot);
      await release();
      _running.remove(id);
      _announce(
        logic.value.finished ? DownloadFinished(id) : const DownloadsUpdated(),
      );
    }
  }

  CancelDownloadResult cancel(String id) {
    final logic = _logics[id];
    final request = _running[id];
    if (logic == null || request == null || !logic.value.cancellable) {
      return const NothingToCancel();
    }
    if (logic.value.waiting) _slots.finish(request.slot);
    logic.input(const CancelDownload());
    return const CancelRequested();
  }

  Future<ResumeDownloadResult> resume(String id) => _commands.run(() async {
    final logic = _logics[id];
    if (logic == null || !logic.value.resumable) return const NothingToResume();
    await _running[id]?.done;
    return switch (await _enqueue(logic.value.record, resume: true)) {
      DownloadAccepted() => const ResumeQueued(),
      DownloadOwnedElsewhere() => const ResumeUnavailable(
        'Another Bestie window is downloading this file.',
      ),
      DownloadsUnavailable() => ResumeUnavailable(
        (_status as DownloadsLedgerUnreadable).reason,
      ),
      _ => const NothingToResume(),
    };
  });

  Future<DiscardDownloadResult> discard(String id) => _commands.run(() async {
    final logic = _logics[id];
    if (logic == null) return const NothingToDiscard();
    cancel(id);
    await _running[id]?.done;
    final plan = logic.value.data.plan.withRecord(logic.value.record);
    return switch (await _remove(plan)) {
      FilesRemoved(:final freedBytes) => DownloadDiscarded(
        freedBytes: freedBytes,
      ),
      FileRemovalFailed(:final path, :final error) => DiscardFailed(
        path: path,
        error: error,
      ),
    };
  });

  Future<DeleteModelResult> deleteCompleted(DownloadedSource source) =>
      _commands.run(() async {
        final plan = _completed[source.downloadId];
        if (plan == null || plan.record.revision != source.revision) {
          return const NothingToDelete();
        }
        return switch (await _remove(plan)) {
          FilesRemoved(:final freedBytes) => ModelDeleted(
            freedBytes: freedBytes,
          ),
          FileRemovalFailed(:final path, :final error) => DeleteFailed(
            path: path,
            error: error,
          ),
        };
      });

  Future<FileRemoval> _remove(DownloadPlan plan) async {
    FileRemoval failed(String error) =>
        FileRemovalFailed(path: plan.firstPath, error: error);
    final lock = await _claim([plan]);
    switch (lock) {
      case AssetBusy():
        return failed('Another Bestie window is using this download.');
      case AssetLockFailed(:final reason):
        return failed(reason);
      case AssetClaimed():
        break;
    }
    try {
      final state = await _ledger.load();
      if (state.error case final reason?) return failed(reason);
      final stored = state.find(plan.id);
      if (stored == null ||
          !_sameFiles(stored, plan.record) ||
          (stored.status == DownloadRecordStatus.completed) !=
              (plan.record.status == DownloadRecordStatus.completed)) {
        _adopt(state);
        return failed('This download has changed. Refresh the library.');
      }
      final result = await _deleteFiles(plan);
      if (result is FileRemovalFailed) return result;
      final update = await _ledger.forget(plan.id);
      if (update.error case final reason?) return failed(reason);
      _completed.remove(plan.id);
      _drop(plan.id);
      _announce();
      return result;
    } finally {
      await lock.release();
    }
  }

  void _listed(ModelListing listing) {
    final finished = _logics.values
        .where(
          (logic) =>
              logic.value.finished &&
              !_running.containsKey(logic.value.data.plan.id),
        )
        .toList();
    for (final logic in finished) {
      final plan = logic.value.data.plan.withRecord(logic.value.record);
      switch (listing) {
        case ModelsListed(:final paths) when paths.contains(plan.firstPath):
          _completed[plan.id] = plan;
          _drop(plan.id);
        case ModelsListed():
          logic.input(const ListingFailed(UnlistedFileMissing()));
        case ModelListingFailed(:final reason):
          logic.input(ListingFailed(UnlistedScanFailed(reason)));
      }
    }
    if (finished.isNotEmpty) _announce();
  }

  void _drop(String id) {
    _bindings.remove(id)?.dispose();
    _logics.remove(id)?.dispose();
  }

  void _announce([DownloadQueueChange change = const DownloadsUpdated()]) =>
      models.publish(
        ModelDownloadSnapshot(
          status: _status,
          downloads: List.unmodifiable(
            _logics.values.map((logic) => logic.value.snapshot),
          ),
          downloadedSources: Map.unmodifiable({
            for (final plan in _completed.values) plan.firstPath: plan.source,
          }),
          queuedPaths: Set.unmodifiable({
            for (final logic in _logics.values) ...logic.value.data.plan.paths,
          }),
        ),
        change,
      );

  Future<void> dispose() async {
    await _commands.settled;
    await _listings.cancel();
    _running.keys.toList().reversed.forEach(cancel);
    await Future.wait(_running.values.map((r) => r.done));
    _logics.keys.toList().forEach(_drop);
    await models.dispose();
  }

  Future<FileRemoval> _deleteFiles(DownloadPlan plan) async {
    final files = [
      for (final path in plan.paths)
        for (final suffix in _leftovers) _fileSystem.file('$path$suffix'),
    ].where((file) => file.existsSync()).toList();
    final freedBytes = files.fold(0, (sum, file) => sum + file.lengthSync());
    try {
      for (final file in files) {
        await file.delete();
      }
    } on FileSystemException catch (error) {
      return FileRemovalFailed(
        path: error.path ?? plan.firstPath,
        error: error.message,
      );
    }
    ModelDownloader.forgetVerification(_fileSystem, plan.job);
    await _removeEmptyFolders(plan);
    return FilesRemoved(freedBytes);
  }

  /// Removes the folders the download's files sat in, deepest first, up to
  /// but not including the models folder, leaving any that still hold
  /// something.
  Future<void> _removeEmptyFolders(DownloadPlan plan) async {
    final folders = {
      for (final path in plan.paths)
        for (
          var folder = _fileSystem.path.dirname(path);
          _fileSystem.path.isWithin(_modelsDir, folder);
          folder = _fileSystem.path.dirname(folder)
        )
          folder,
    }.toList()..sort((first, second) => second.length.compareTo(first.length));
    for (final folder in folders) {
      try {
        await _fileSystem.directory(folder).delete();
      } on FileSystemException {
        continue;
      }
    }
  }
}

class _Request {
  _Request(this.slot);
  final DownloadSlot slot;
  late final Future<void> done;
}
