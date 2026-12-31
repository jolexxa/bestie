import 'dart:async';

import 'package:asset_download_repository/src/asset_download_repository.dart';
import 'package:clock/clock.dart';
import 'package:intentions/intentions.dart';
import 'package:model_index_store/model_index_store.dart';

/// One short metadata transaction at a time. Asset locks are always
/// acquired first and held through the final write.
@PartOf(AssetDownloadRepository)
class LedgerWriter {
  LedgerWriter(this.store, this._clock);

  final DownloadLedgerStore store;
  final Clock _clock;
  Future<void> _tail = Future.value();

  Future<LedgerState> load({bool migrate = false}) => _run(migrate: migrate);

  Future<LedgerState> save(
    DownloadRecord record, {
    List<DownloadRecord> additional = const [],
    Set<String> forget = const {},
  }) => _run(record: record, forget: forget, additional: additional);

  Future<LedgerState> forget(String id) => _run(forget: {id});

  Future<LedgerState> _run({
    DownloadRecord? record,
    List<DownloadRecord> additional = const [],
    Set<String> forget = const {},
    bool migrate = false,
  }) {
    final next = _tail.then(
      (_) => _update(record, forget, additional, migrate: migrate),
    );
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<LedgerState> _update(
    DownloadRecord? record,
    Set<String> forget,
    List<DownloadRecord> additional, {
    required bool migrate,
  }) async {
    var lock = await store.lock();
    // Brief contention between independent writers is normal. Never
    // wait out another window's asset ownership.
    for (var i = 0; !migrate && lock is LedgerLockHeld && i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      lock = await store.lock();
    }
    if (lock is! LedgerLockAcquired) {
      final read = await store.read();
      return LedgerState(
        records: read is StoreLoaded<DownloadLedger>
            ? read.value.downloads
            : const [],
        busy: lock is LedgerLockHeld,
        error: lock is LedgerLockFailed
            ? 'Cannot lock the download ledger. ${lock.reason}'
            : 'Another window is updating the download ledger.',
      );
    }
    try {
      final DownloadLedger ledger;
      switch (await store.read()) {
        case StoreLoaded(:final value):
          ledger = value;
        case StoreAbsent():
          ledger = DownloadLedger.empty;
        case StoreUnreadable(:final reason):
          return LedgerState(error: reason);
        case StoreCorrupt(:final reason):
          if (!migrate) return LedgerState(error: reason);
          return switch (await store.setAside(_clock.now())) {
            StoreSetAside(:final movedTo) => LedgerState(
              recovered: reason,
              movedTo: movedTo,
            ),
            StoreSetAsideFailed(:final reason) => LedgerState(error: reason),
          };
      }
      if (ledger.version > DownloadLedger.currentVersion ||
          ledger.version < 1) {
        return const LedgerState(error: 'Unsupported download ledger version.');
      }
      final legacy = ledger.version < DownloadLedger.currentVersion;
      final records = {
        for (final entry in ledger.downloads)
          entry.id: legacy && entry.status == DownloadRecordStatus.pending
              ? entry.copyWith(status: DownloadRecordStatus.paused)
              : entry,
      };
      forget.forEach(records.remove);
      if (record != null) records[record.id] = record;
      for (final extra in additional) {
        records[extra.id] = extra;
      }
      final entries = List<DownloadRecord>.unmodifiable(records.values);
      if (legacy || record != null || forget.isNotEmpty) {
        final result = await store.write(
          DownloadLedger(
            version: DownloadLedger.currentVersion,
            downloads: entries,
          ),
        );
        if (result case StoreWriteFailed(:final reason)) {
          return LedgerState(error: reason, records: ledger.downloads);
        }
      }
      return LedgerState(records: entries);
    } finally {
      await store.unlock();
    }
  }
}

@model
final class LedgerState {
  const LedgerState({
    this.records = const [],
    this.error,
    this.busy = false,
    this.recovered,
    this.movedTo,
  });
  final List<DownloadRecord> records;
  final String? error;
  final bool busy;
  final String? recovered;
  final String? movedTo;

  DownloadRecord? find(String id) =>
      records.where((record) => record.id == id).firstOrNull;
}
