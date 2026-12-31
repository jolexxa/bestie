import 'dart:async';

import 'package:asset_download_repository/src/downloads/asset_transfers.dart';
import 'package:asset_download_repository/src/downloads/download_queue.dart';
import 'package:asset_download_repository/src/downloads/ledger_writer.dart';
import 'package:asset_download_repository/src/downloads/model_installer.dart';
import 'package:asset_download_repository/src/downloads/ownership.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:test/test.dart';

import '../support/download_fixtures.dart';

class _MockDownloader extends Mock implements AssetTransfers {}

class _MockLedgerStore extends Mock implements DownloadLedgerStore {}

String _idOf(String name) => 'org/$name:$name-Q4_K_M.gguf';

String _pathOf(String name) => '/models/org/$name/$name-Q4_K_M.gguf';

DownloadRecord _record(
  String name, {
  DownloadRecordStatus status = DownloadRecordStatus.pending,
  String? file,
  String? repo,
}) => downloadRecord(
  id: _idOf(name),
  repo: repo ?? 'org/$name',
  status: status,
  files: [
    DownloadRecordFile(
      path: file ?? '$name-Q4_K_M.gguf',
      url: 'https://huggingface.co/org/$name/resolve/abc/$name-Q4_K_M.gguf',
      bytes: 100,
    ),
  ],
);

void main() {
  late _MockDownloader downloader;
  late MockInstaller installer;
  late _MockLedgerStore ledger;
  late MemoryFileSystem fileSystem;
  late Map<String, ScriptedRun> runs;
  late List<DownloadLedger> written;
  late List<DownloadQueueChange> changes;
  late DownloadQueue queue;

  setUpAll(() {
    registerAssembly();
    registerFallbackValue(const DownloadJob(directory: '', files: []));
    registerFallbackValue(DownloadLedger.empty);
    registerFallbackValue(DateTime(2026));
  });

  var disk = DownloadLedger.empty;
  var claims = <String>{};
  var metadataLocked = false;
  var denyDelete = false;
  void seed(
    List<DownloadRecord> records, {
    int version = DownloadLedger.currentVersion,
  }) {
    disk = DownloadLedger(version: version, downloads: records);
  }

  void start() {
    queue = DownloadQueue(
      modelsDir: '/models',
      downloader: downloader,
      installer: installer,
      ledger: LedgerWriter(ledger, const Clock()),
      fileSystem: fileSystem,
      ownership: DownloadOwnership(ledger, fileSystem),
      slots: DownloadSlots(),
    );
    queue.models.changes.listen(changes.add);
  }

  setUp(() {
    downloader = _MockDownloader();
    installer = MockInstaller();
    ledger = _MockLedgerStore();
    denyDelete = false;
    fileSystem = MemoryFileSystem.test(
      opHandle: (path, operation) {
        if (denyDelete && operation == FileSystemOp.delete) {
          throw FileSystemException('denied', path);
        }
      },
    );
    runs = {};
    written = [];
    changes = [];
    disk = DownloadLedger.empty;
    claims = {};
    metadataLocked = false;
    when(() => downloader.start(any())).thenAnswer((invocation) {
      expect(metadataLocked, isFalse);
      expect(claims, isNotEmpty);
      final job = invocation.positionalArguments.single as DownloadJob;
      final transfer = ScriptedRun();
      runs[job.files.first.relativePath] = transfer;
      return transfer.run;
    });
    when(ledger.lock).thenAnswer((_) async {
      expect(metadataLocked, isFalse);
      metadataLocked = true;
      return const LedgerLockAcquired();
    });
    when(ledger.unlock).thenAnswer((_) async {
      metadataLocked = false;
    });
    when(() => ledger.claim(any())).thenAnswer((call) async {
      final keys = call.positionalArguments.single as Set<String>;
      if (keys.any(claims.contains)) return const AssetBusy();
      claims.addAll(keys);
      return AssetClaimed(() async {
        claims.removeAll(keys);
      });
    });
    when(ledger.read).thenAnswer((_) async => StoreLoaded(disk));
    when(() => ledger.write(any())).thenAnswer((call) async {
      expect(metadataLocked, isTrue);
      disk = call.positionalArguments.single as DownloadLedger;
      written.add(disk);
      return const StoreWritten();
    });
    start();
  });

  tearDown(() async {
    for (final run in runs.values.where((r) => !r.result.isCompleted)) {
      run.cancelsWhenAsked();
    }
    await queue.dispose();
    expect(claims, isEmpty);
  });

  ScriptedRun runOf(String name) => runs['$name-Q4_K_M.gguf']!;
  Future<void> request(String name) async {
    expect(await queue.enqueue(_record(name)), isA<DownloadAccepted>());
    await pumpEventQueue();
  }

  void writeFile(String path) => fileSystem.file(path)
    ..createSync(recursive: true)
    ..writeAsStringSync('abc');

  test('Windows aliases normalize before the first file is created', () async {
    final windows = MemoryFileSystem.test(style: FileSystemStyle.windows);
    final ownership = DownloadOwnership(ledger, windows);
    const job = DownloadJob(
      directory: 'C:/Models',
      files: [
        DownloadFile(
          url: 'https://user@hf.co/org/model/raw/abc/file.gguf?token=secret',
          relativePath: 'file.gguf',
          bytes: 1,
        ),
      ],
    );
    final claim =
        await ownership.claim(
              job,
              id: 'model',
              destinations: ['C:/Models/file.gguf'],
              root: job.directory,
            )
            as AssetClaimed;
    final original = claims.toSet();
    expect(
      original,
      contains('source:huggingface.co/org/model/resolve/abc/file.gguf'),
    );
    expect(original.any((key) => key.contains('secret')), isFalse);
    await claim.release();
    windows
        .directory(windows.path.normalize(job.directory))
        .createSync(recursive: true);
    final repeat =
        await ownership.claim(
              job,
              id: 'model',
              destinations: ['C:/Models/File.GGUF'],
              root: job.directory,
            )
            as AssetClaimed;
    expect(claims, original);
    await repeat.release();
  });

  test('headless readers publish provenance without claiming locks', () async {
    seed([
      _record('done', status: DownloadRecordStatus.completed),
      _record('pending'),
    ]);
    await queue.dispose();
    start();
    await queue.models.loaded;
    expect(queue.models.current.downloadedSources.keys, [_pathOf('done')]);
    expect(queue.models.current.queuedPaths, {_pathOf('pending')});
    verifyNever(ledger.lock);
    verifyNever(() => ledger.claim(any()));
    expect(runs, isEmpty);
  });

  test(
    'legacy interruption becomes paused under the metadata lock only',
    () async {
      seed([
        _record('done', status: DownloadRecordStatus.completed),
        _record('pending'),
        _record('paused', status: DownloadRecordStatus.paused),
        _record('failed', status: DownloadRecordStatus.failed),
      ], version: 1);
      expect(await queue.restore(), isA<LedgerRestored>());
      expect(written.single.version, DownloadLedger.currentVersion);
      expect(disk.downloads.map((r) => r.status), [
        DownloadRecordStatus.completed,
        DownloadRecordStatus.paused,
        DownloadRecordStatus.paused,
        DownloadRecordStatus.failed,
      ]);
      expect(queue.models.current.downloads.map((d) => d.status), [
        isA<DownloadPausedStatus>(),
        isA<DownloadPausedStatus>(),
        isA<DownloadFailedStatus>(),
      ]);
      await queue.restore();
      expect(written, hasLength(1));
      expect(metadataLocked, isFalse);
      expect(runs, isEmpty);
      verifyNever(() => ledger.claim(any()));
    },
  );

  test('defers migration and never takes over on lock release', () async {
    seed([_record('paused')], version: 1);
    when(ledger.lock).thenAnswer((_) async => const LedgerLockHeld());
    expect(await queue.restore(), isA<LedgerManagedElsewhere>());
    expect(written, isEmpty);
    when(ledger.lock).thenAnswer((_) async {
      metadataLocked = true;
      return const LedgerLockAcquired();
    });
    await queue.restore();
    expect(runs, isEmpty);
    expect(
      await queue.enqueue(_record('paused')),
      isA<DownloadAlreadyQueued>(),
    );
    expect(runs, isEmpty);
    expect(await queue.resume(_idOf('paused')), isA<ResumeQueued>());
    await pumpEventQueue();
    expect(runs, hasLength(1));
  });

  test('lock errors preserve browsing but block all writes', () async {
    seed([_record('done', status: DownloadRecordStatus.completed)]);
    when(ledger.lock).thenAnswer((_) async => const LedgerLockFailed('denied'));
    expect(await queue.restore(), isA<LedgerUnreadable>());
    expect(queue.models.current.downloadedSources.keys, [_pathOf('done')]);
    expect(await queue.enqueue(_record('new')), isA<DownloadsUnavailable>());
    expect(written, isEmpty);
    expect(runs, isEmpty);
  });

  test('refuses creation failures and partial claims', () async {
    when(
      () => ledger.claim(any()),
    ).thenAnswer((_) async => const AssetLockFailed('denied'));
    expect(await queue.enqueue(_record('new')), isA<DownloadsUnavailable>());
    when(() => ledger.claim(any())).thenAnswer((_) async => const AssetBusy());
    expect(await queue.enqueue(_record('new')), isA<DownloadOwnedElsewhere>());
    expect(written, isEmpty);
    expect(runs, isEmpty);
  });

  test('will not issue a request until intent is durable', () async {
    when(
      () => ledger.write(any()),
    ).thenAnswer((_) async => const StoreWriteFailed('disk full'));
    expect(await queue.enqueue(_record('new')), isA<DownloadsUnavailable>());
    expect(runs, isEmpty);
    expect(claims, isEmpty);
  });

  test('never writes outside the folder or follows a link', () async {
    seed([_record('unsafe', file: '../unsafe.gguf')]);
    expect((await queue.restore() as LedgerRestored).dropped, hasLength(1));
    expect(
      await queue.enqueue(_record('unsafe', file: '../../unsafe')),
      isA<DownloadRejected>(),
    );
    fileSystem.link(_pathOf('alias')).createSync('/external', recursive: true);
    expect(await queue.enqueue(_record('alias')), isA<DownloadsUnavailable>());
    expect(runs, isEmpty);
  });

  test('recovers corrupt metadata only on an explicit restore', () async {
    when(ledger.read).thenAnswer((_) async => const StoreCorrupt('bad'));
    when(
      () => ledger.setAside(any()),
    ).thenAnswer((_) async => const StoreSetAside('/old'));
    await queue.dispose();
    start();
    expect(await queue.models.loaded, isA<LedgerUnreadable>());
    verifyNever(() => ledger.setAside(any()));
    expect(await queue.restore(), isA<LedgerSetAside>());
    when(
      () => ledger.setAside(any()),
    ).thenAnswer((_) async => const StoreSetAsideFailed('denied'));
    expect(await queue.restore(), isA<LedgerUnreadable>());
    expect(written, isEmpty);
  });

  test('the second writer preserves every unrelated change', () async {
    await request('first');
    final other = _record('other', status: DownloadRecordStatus.failed);
    seed([...disk.downloads, other]);
    await runOf('first').settle(const DownloadCompleted());
    await pumpEventQueue();
    expect(disk.downloads.last, other);
    expect(disk.downloads.first.status, DownloadRecordStatus.completed);
    expect(changes.last, isA<DownloadFinished>());
    queue.models.listed(const ModelListingFailed('disk gone'));
    expect(
      (queue.models.current.downloads.single.status as DownloadUnlistedStatus)
          .reason,
      isA<UnlistedScanFailed>(),
    );
    queue.models.listed(ModelsListed({_pathOf('first')}));
    expect(queue.models.current.downloads, isEmpty);
  });

  test(
    'only live requests get slots and queued cancellation stays paused',
    () async {
      for (final name in ['first', 'second', 'third', 'last']) {
        await request(name);
      }
      expect(runs, hasLength(2));
      expect(queue.cancel(_idOf('third')), isA<CancelRequested>());
      await runOf('first').settle(const DownloadCompleted());
      await pumpEventQueue();
      expect(runs.keys, contains('last-Q4_K_M.gguf'));
      expect(runs.keys, isNot(contains('third-Q4_K_M.gguf')));
      expect(disk.downloads[2].status, DownloadRecordStatus.paused);
      expect(queue.cancel('missing'), isA<NothingToCancel>());
      expect(await queue.resume('missing'), isA<NothingToResume>());
    },
  );

  test(
    'a stale discard cannot remove a file another owner completed',
    () async {
      seed([_record('first')]);
      await queue.restore();
      writeFile(_pathOf('first'));
      seed([_record('first', status: DownloadRecordStatus.completed)]);
      expect(await queue.discard(_idOf('first')), isA<DiscardFailed>());
      expect(fileSystem.file(_pathOf('first')).existsSync(), isTrue);
      expect(written, isEmpty);
    },
  );

  test('acquires all destinations before scheduling a bundle', () async {
    await request('shared');
    final result = await queue.bundle(_record('another'), _record('shared'));
    expect(result.model, isA<DownloadOwnedElsewhere>());
    expect(runs, hasLength(1));
    expect(written, hasLength(1));
  });

  test(
    'holds the asset through installation and metadata publication',
    () async {
      final done = Completer<InstallationResult>();
      when(() => installer.install(any())).thenAnswer((_) => done.future);
      await queue.enqueue(pairedRecord);
      await pumpEventQueue();
      await runs[backbone]!.settle(const DownloadCompleted());
      await pumpEventQueue();
      expect(metadataLocked, isFalse);
      expect(claims, isNotEmpty);
      final other = downloadRecord(
        files: const [
          DownloadRecordFile(
            path: 'Qwen4-UD-IQ2_XXS-00002-of-00002.gguf',
            url: 'https://hf.test/other',
            bytes: 100,
          ),
        ],
      );
      expect(await queue.enqueue(other), isA<DownloadOwnedElsewhere>());
      done.complete(const InstallationComplete());
      await pumpEventQueue();
      expect(claims, isEmpty);
      expect(disk.downloads.single.status, DownloadRecordStatus.completed);
    },
  );

  test('a projector is rejected before an unsafe bundle starts', () async {
    final result = await queue.bundle(
      _record('safe'),
      _record('bad', repo: '../bad'),
    );
    expect(result.model, isA<DownloadRejected>());
    expect(result.projector, isNull);
    expect(runs, isEmpty);
  });

  test(
    'companion already supplied with a matching digest is verified again',
    () async {
      final companion = pairedRecord.copyWith(
        id: 'companion',
        files: [pairedRecord.files.last],
        status: DownloadRecordStatus.completed,
      );
      seed([companion]);
      await queue.restore();
      final result = await queue.enqueue(pairedRecord);
      expect(result, isA<DownloadAccepted>());
      expect(disk.downloads.single.id, pairedRecord.id);
      await pumpEventQueue();
      expect(runs.keys, [backbone]);
    },
  );

  test('a repeated model selection can add a missing projector', () async {
    await request('model');
    final result = await queue.bundle(_record('model'), _record('projector'));
    expect(result.model, isA<DownloadAlreadyQueued>());
    expect(result.projector, isA<DownloadAccepted>());
    await pumpEventQueue();
    expect(runs, hasLength(2));
  });

  test('resume rechecks both ownership and the latest record', () async {
    final record = _record('paused');
    seed([record]);
    await queue.restore();
    claims.add('job:${record.id}');
    expect(await queue.resume(record.id), isA<ResumeUnavailable>());
    claims.clear();
    seed([]);
    expect(await queue.resume(record.id), isA<NothingToResume>());
    seed([record]);
    await queue.restore();
    when(
      () => ledger.claim(any()),
    ).thenAnswer((_) async => const AssetLockFailed('denied'));
    expect(
      (await queue.resume(record.id) as ResumeUnavailable).reason,
      'denied',
    );
    expect((await queue.discard(record.id) as DiscardFailed).error, 'denied');
    expect(runs, isEmpty);
  });

  test('a read failure or corrupt ledger is not silently replaced', () async {
    when(ledger.read).thenAnswer((_) async => const StoreUnreadable('offline'));
    expect(await queue.restore(), isA<LedgerUnreadable>());
    when(ledger.read).thenAnswer((_) async => const StoreCorrupt('bad'));
    expect(await queue.enqueue(_record('new')), isA<DownloadsUnavailable>());
    expect(written, isEmpty);
  });

  test(
    'metadata contention retries without starting a second transfer',
    () async {
      var held = true;
      when(ledger.lock).thenAnswer((_) async {
        if (held) {
          held = false;
          return const LedgerLockHeld();
        }
        metadataLocked = true;
        return const LedgerLockAcquired();
      });
      await request('single');
      when(
        () => ledger.write(any()),
      ).thenAnswer((_) async => const StoreWriteFailed('full'));
      await runOf('single').settle(const DownloadCancelled());
      await pumpEventQueue();
      expect(queue.models.current.status, isA<DownloadsLedgerNotSaved>());
      expect(runs, hasLength(1));
    },
  );

  test('a file refusing deletion keeps its provenance', () async {
    final record = _record('done', status: DownloadRecordStatus.completed);
    seed([record]);
    await queue.restore();
    writeFile(_pathOf('done'));
    denyDelete = true;
    final source = queue.models.current.downloadedSources.values.single;
    final result = await queue.deleteCompleted(source);
    expect((result as DeleteFailed).error, 'denied');
    expect(queue.models.current.downloadedSources.values.single, source);
    expect(written, isEmpty);
  });

  test('linked partial targets are never overwritten', () async {
    fileSystem
        .link('${_pathOf('x')}.part')
        .createSync('/external', recursive: true);
    expect(await queue.enqueue(_record('x')), isA<DownloadsUnavailable>());
    when(
      () => ledger.claim(any()),
    ).thenThrow(const FileSystemException('offline'));
    expect(await queue.enqueue(_record('new')), isA<DownloadsUnavailable>());
    expect(written, isEmpty);
  });

  test('restored shard progress reflects transferred files on disk', () async {
    seed([pairedRecord.copyWith(receivedBytes: 99)]);
    fileSystem.file('/models/org/model-GGUF/$backbone')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(50, 0));
    await queue.restore();
    final status =
        queue.models.current.downloads.single.status as DownloadPausedStatus;
    expect(status.receivedBytes, 50);
    expect(runs, isEmpty);
  });
}
