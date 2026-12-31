import 'dart:async';

import 'package:asset_download_repository/src/asset_download_repository.dart';
import 'package:asset_download_repository/src/downloads/asset_transfers.dart';
import 'package:asset_download_repository/src/downloads/ledger_writer.dart';
import 'package:asset_download_repository/src/downloads/ownership.dart';
import 'package:asset_download_repository/src/speech_pack.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:intentions/intentions.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:rxdart/rxdart.dart';

enum _Intent { inspect, download, remove }

@PartOf(AssetDownloadRepository)
class SpeechInstallation {
  SpeechInstallation({
    required this.store,
    required this.downloader,
    required this.ledger,
    required this.ownership,
    required this.slots,
    required this.diskSpace,
  });

  final SpeechPackStore store;
  final AssetTransfers downloader;
  final LedgerWriter ledger;
  final DownloadOwnership ownership;
  final DownloadSlots slots;
  final DiskSpaceDataSource diskSpace;
  final _commands = DownloadActions();
  final BehaviorSubject<SpeechPackState> _states = BehaviorSubject.seeded(
    const SpeechPackState(status: SpeechPackStatus.absent),
  );
  ValueStream<SpeechPackState> get states => _states.stream;
  _Installation? _active;

  Future<SpeechPackState> refresh() => _request(_Intent.inspect);
  Future<SpeechPackState> download() => _request(_Intent.download);
  Future<SpeechPackState> remove() => _request(_Intent.remove);

  Future<bool> hasFiles() => _commands.run(() async {
    if (_active != null || states.value.status == SpeechPackStatus.failed) {
      return false;
    }
    try {
      return store.hasFiles(store.read());
    } on Object {
      // Setup reports damaged or missing release metadata.
      return false;
    }
  });

  Future<SpeechPackAccess> acquire() async {
    try {
      final plan = store.read();
      final claim = await ownership.shareDirectory(plan);
      return switch (claim) {
        AssetBusy() => const SpeechPackRefused(
          'Voice models are busy. Try again.',
        ),
        AssetLockFailed(:final reason) => SpeechPackRefused(reason),
        AssetClaimed() => await _verify(plan, claim),
      };
    } on Object catch (error) {
      return SpeechPackRefused('Could not open voice models. $error');
    }
  }

  Future<SpeechPackAccess> _verify(
    SpeechPackDefinition plan,
    AssetClaimed claim,
  ) async {
    String reason;
    try {
      if (await store.ready(plan)) {
        _emit(plan.state(SpeechPackStatus.ready));
        return SpeechPackInUse(
          asr: plan.asr,
          tts: plan.tts,
          voices: plan.voices,
          release: claim.release,
        );
      }
      reason = 'Voice models changed. Check the installation and try again.';
    } on Object catch (error) {
      reason = 'Could not open voice models. $error';
    }
    try {
      _emit(plan.state(SpeechPackStatus.failed, reason: reason));
      return SpeechPackRefused(reason);
    } finally {
      await claim.release();
    }
  }

  Future<SpeechPackState> pause() => _commands.run(() async {
    final active = _active;
    if (active != null) {
      active.cancel(slots);
      await active.done;
    }
    return states.value;
  });

  Future<SpeechPackState> _request(_Intent intent) {
    final expected = states.value.status;
    return _commands.run(() async {
      if (_active != null) return states.value;
      try {
        final plan = store.read();
        final result = await _check(plan, intent, expected);
        return _emit(result);
      } on Object catch (error) {
        return _emit(
          SpeechPackState(
            status: SpeechPackStatus.failed,
            reason:
                'Could not check speech files. Reinstall Bestie if its '
                'speech assets are damaged. $error',
          ),
        );
      }
    });
  }

  SpeechPackState _emit(SpeechPackState state) {
    _states.add(state);
    return state;
  }

  Future<SpeechPackState> _check(
    SpeechPackDefinition plan,
    _Intent intent,
    SpeechPackStatus expected,
  ) async {
    if (intent == _Intent.inspect && await store.ready(plan)) {
      return plan.state(SpeechPackStatus.ready);
    }
    final claim = await ownership.claim(
      plan.job,
      destinations: plan.directories,
      contents: plan.contents,
      root: plan.root,
      id: plan.id,
    );
    switch (claim) {
      case AssetBusy():
        return plan.state(SpeechPackStatus.busy);
      case AssetLockFailed(:final reason):
        if (await store.ready(plan)) {
          return plan.state(SpeechPackStatus.ready, reason: reason);
        }
        return plan.state(SpeechPackStatus.failed, reason: reason);
      case AssetClaimed():
        break;
    }
    var retained = false;
    try {
      final ready = await store.ready(plan);
      if (ready &&
          (intent != _Intent.remove || expected != SpeechPackStatus.ready)) {
        return plan.state(SpeechPackStatus.ready);
      }
      final snapshot = await ledger.load();
      if (snapshot.error case final reason?) {
        return plan.state(
          ready ? SpeechPackStatus.ready : SpeechPackStatus.failed,
          reason: reason,
        );
      }
      final record = snapshot.find(plan.id);
      if (intent == _Intent.remove) {
        await store.remove(plan, installed: ready || store.installed(plan));
        final change = await ledger.forget(plan.id);
        if (change.error case final reason?) {
          return plan.state(SpeechPackStatus.failed, reason: reason);
        }
        return plan.state(SpeechPackStatus.absent);
      }
      final verified = await store.verifiedBytes(plan);
      final saved =
          verified + ownership.savedBytes(plan.job, includeShards: false);
      final damaged = store.installed(plan);
      final status = damaged || record?.status == DownloadRecordStatus.failed
          ? SpeechPackStatus.failed
          : record != null || store.staged(plan)
          ? SpeechPackStatus.paused
          : SpeechPackStatus.absent;
      if (intent == _Intent.inspect ||
          (status != SpeechPackStatus.absent &&
              expected != SpeechPackStatus.paused &&
              expected != SpeechPackStatus.failed)) {
        return plan.state(
          status,
          saved: saved,
          verified: verified,
          reason: damaged
              ? 'The voice models are damaged. Retry to repair them.'
              : record?.failure,
        );
      }

      final space = diskSpace.availableBytes(store.volumePath);
      final required = plan.job.totalBytes - saved + 1024 * 1024;
      if (space < required) {
        return plan.state(
          SpeechPackStatus.failed,
          saved: saved,
          verified: verified,
          reason:
              'Need ${(required / 1e6).ceil()} MB free to install '
              'voice models.',
        );
      }
      final pending = plan.record(DownloadRecordStatus.pending, saved);
      final state = await ledger.save(pending);
      if (state.error case final reason?) {
        return plan.state(
          SpeechPackStatus.failed,
          reason: reason,
          saved: saved,
          verified: verified,
        );
      }
      final operation = _active = _Installation(slots.request());
      retained = true;
      operation.done = _execute(operation, plan, claim);
      return plan.state(
        SpeechPackStatus.active,
        saved: saved,
        verified: verified,
      );
    } finally {
      if (!retained) await claim.release();
    }
  }

  Future<void> _execute(
    _Installation operation,
    SpeechPackDefinition plan,
    AssetClaimed claim,
  ) async {
    var status = DownloadRecordStatus.paused;
    String? reason;
    var saved = 0;
    var verified = 0;
    try {
      try {
        final run = await operation.start(store, downloader, plan);
        if (run != null) {
          final progress = run.progress.listen((p) {
            if (!identical(_active, operation) || operation.cancelled) return;
            _emit(
              plan.state(
                SpeechPackStatus.active,
                saved: p.receivedBytes,
                verified: p.verifiedBytes,
              ),
            );
          });
          final result = await run.result.whenComplete(progress.cancel);
          operation.run = null;
          switch (result) {
            case DownloadCompleted():
              if (!operation.cancelled) {
                await store.publish(plan);
                status = DownloadRecordStatus.completed;
              }
            case DownloadChecksumMismatch(:final file):
              reason = 'Checksum mismatch for ${file.relativePath}.';
            case DownloadFailed(:final message):
              reason = message;
            case DownloadCancelled():
              break;
          }
        }
        if (status == DownloadRecordStatus.completed) {
          saved = verified = plan.job.totalBytes;
        } else {
          verified = await store.verifiedBytes(plan);
          saved =
              verified + ownership.savedBytes(plan.job, includeShards: false);
        }
      } on Object catch (error) {
        reason = 'Voice model installation failed. $error';
      }
      if (reason != null) status = DownloadRecordStatus.failed;
      final result = await ledger.save(plan.record(status, saved, reason));
      reason = result.error ?? reason;
    } finally {
      slots.finish(operation.slot);
      await claim.release();
      if (identical(_active, operation)) {
        _active = null;
        _emit(
          plan.state(
            switch (status) {
              DownloadRecordStatus.completed => SpeechPackStatus.ready,
              _ when reason != null => SpeechPackStatus.failed,
              _ => SpeechPackStatus.paused,
            },
            reason: reason,
            saved: saved,
            verified: verified,
          ),
        );
      }
    }
  }

  Future<void> dispose() async {
    await pause();
    await _states.close();
  }
}

class _Installation {
  _Installation(this.slot);
  final DownloadSlot slot;
  late final Future<void> done;
  DownloadRun? run;
  bool cancelled = false;

  Future<DownloadRun?> start(
    SpeechPackStore store,
    AssetTransfers downloader,
    SpeechPackDefinition plan,
  ) async {
    if (!await slot.started || cancelled) return null;
    await store.stageRecognizer(plan);
    if (cancelled) return null;
    return run = downloader.start(plan.job);
  }

  void cancel(DownloadSlots slots) {
    cancelled = true;
    if (slot.waiting) slots.finish(slot);
    run?.cancel();
  }
}

extension on SpeechPackDefinition {
  SpeechPackState state(
    SpeechPackStatus status, {
    int saved = 0,
    int verified = 0,
    String? reason,
  }) {
    final ready = status == SpeechPackStatus.ready;
    return SpeechPackState(
      status: status,
      transferredBytes: ready ? job.totalBytes : saved,
      verifiedBytes: ready ? job.totalBytes : verified,
      totalBytes: job.totalBytes,
      reason: reason,
      notices: notices,
    );
  }

  DownloadRecord record(
    DownloadRecordStatus status,
    int saved, [
    String? failure,
  ]) => DownloadRecord(
    id: id,
    kind: DownloadKind.speech,
    repo: 'bestie/speech',
    quant: id,
    revision: SpeechPackStore.manifestDigest,
    files: [
      for (final file in job.files)
        DownloadRecordFile(
          path: file.relativePath,
          bytes: file.bytes,
          url: file.url,
          sha256: file.sha256,
        ),
    ],
    status: status,
    receivedBytes: saved,
    failure: failure,
  );
}
