import 'dart:async';

import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:clock/clock.dart';
import 'package:file/memory.dart';
import 'package:gguf_io/testing.dart';
import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:test/test.dart';

import 'support/download_fixtures.dart';
import 'support/fixtures.dart';

class _Space extends Mock implements DiskSpaceDataSource {}

class _MockHub extends Mock implements HubClient {}

class _MockDownloader extends Mock implements ModelDownloader {}

class _MockIndexStore extends Mock implements ModelIndexStore {}

class _MockLedgerStore extends Mock implements DownloadLedgerStore {}

const _doneId = 'org/Done-GGUF:Done-Q4_K_M.gguf';
const _donePath = '/models/org/Done-GGUF/Done-Q4_K_M.gguf';
const _newId = 'org/New-GGUF:New-Q4_K_M.gguf';
const _newPath = '/models/org/New-GGUF/New-Q4_K_M.gguf';

void main() {
  late AssetDownloadRepository downloads;
  late _MockHub hub;
  late _MockDownloader downloader;
  late _MockIndexStore indexStore;
  late _MockLedgerStore ledgerStore;
  late MemoryFileSystem fileSystem;
  late List<ScriptedRun> runs;
  late List<ModelIndex> indexes;
  late LocalModelsRepository repository;

  setUpAll(() {
    registerFallbackValue(const DownloadJob(directory: '', files: []));
    registerFallbackValue(DownloadLedger.empty);
    registerFallbackValue(const ModelIndex(version: 1, models: []));
    registerFallbackValue(RepoId.tryParse('a/b'));
  });

  setUp(() {
    hub = _MockHub();
    downloader = _MockDownloader();
    indexStore = _MockIndexStore();
    ledgerStore = _MockLedgerStore();
    fileSystem = MemoryFileSystem.test();
    runs = [];
    indexes = [];
    when(() => downloader.start(any())).thenAnswer((_) {
      final transfer = ScriptedRun();
      runs.add(transfer);
      return transfer.run;
    });
    when(() => indexStore.write(any())).thenAnswer((invocation) async {
      indexes.add(invocation.positionalArguments.single as ModelIndex);
      return const StoreWritten();
    });
    when(() => ledgerStore.lock()).thenAnswer(
      (_) async => const LedgerLockAcquired(),
    );
    when(() => ledgerStore.unlock()).thenAnswer((_) async {});
    when(
      () => ledgerStore.claim(any()),
    ).thenAnswer((_) async => AssetClaimed(() async {}));
    var ledger = DownloadLedger(
      version: DownloadLedger.currentVersion,
      downloads: [
        downloadRecord(
          id: _doneId,
          repo: 'org/Done-GGUF',
          status: DownloadRecordStatus.completed,
          files: const [
            DownloadRecordFile(
              path: 'Done-Q4_K_M.gguf',
              url: 'https://hf.test/Done-Q4_K_M.gguf',
              bytes: 100,
            ),
          ],
        ),
      ],
    );
    when(() => ledgerStore.write(any())).thenAnswer((call) async {
      ledger = call.positionalArguments.single as DownloadLedger;
      return const StoreWritten();
    });
    when(() => ledgerStore.read()).thenAnswer((_) async => StoreLoaded(ledger));
    when(
      () => hub.resolveFileUrl(any(), any(), revision: any(named: 'revision')),
    ).thenAnswer(
      (invocation) => Uri.parse(
        'https://hf.test/${invocation.positionalArguments[1] as String}',
      ),
    );
    when(() => hub.getModel(any())).thenAnswer(
      (_) async => const HfRepoResolved(
        HfModel(
          id: 'org/New-GGUF',
          sha: 'abc',
          siblings: [
            SiblingInfo(
              relativeFilename: 'New-Q4_K_M.gguf',
              lfs: LfsInfo(sha256: 'feed', size: 100),
            ),
          ],
        ),
      ),
    );

    writeGguf(fileSystem, _donePath, name: 'Done');
    writeGguf(fileSystem, '/models/Loose-Q4_K_M.gguf', name: 'Loose');
    writeGguf(fileSystem, '/mine/b/Beta-Q4_K_M.gguf', name: 'Beta');
    writeGguf(fileSystem, '/mine/a/Alpha-Q4_K_M.gguf', name: 'alpha');
    writeGguf(
      fileSystem,
      '/mine/Aardvark-Q4_K_M.gguf',
      name: 'Aardvark',
      architecture: 'granitehybrid',
    );

    downloads = AssetDownloadRepository(
      hashes: MockHashes(),
      downloader: downloader,
      ledgerStore: ledgerStore,
      diskSpace: _Space(),
      modelsDir: '/models',
      speechDir: '/speech',
      speechAssetsDir: null,
      fileSystem: fileSystem,
      clock: Clock.fixed(DateTime(2026, 10, 4)),
    );
    repository = LocalModelsRepository(
      modelsDir: '/models/',
      folders: ['/mine/./'],
      hub: hub,
      downloads: downloads.models,
      indexStore: indexStore,
      fileSystem: fileSystem,
    );
  });

  tearDown(() async {
    for (final run in runs.where((r) => !r.result.isCompleted)) {
      run.cancelsWhenAsked();
    }
    await repository.dispose();
    await downloads.dispose();
  });

  Future<DeleteModelResult> delete(String id) async {
    final result = await downloads.deleteModel(
      repository.current.assetById(id),
    );
    if (result is ModelDeleted) repository.deleted(id);
    return result;
  }

  List<String> names(Iterable<LocalModel> models) => [
    for (final model in models) model.displayName,
  ];

  LocalModel modelNamed(String name) => repository.current.models.singleWhere(
    (model) => model.displayName == name,
  );

  Future<RepoQuant> newQuant() async =>
      (await repository.resolveRepo('org/New-GGUF') as RepoResolved)
          .quants
          .single;

  Future<void> settle() async {
    await pumpEventQueue();
    await repository.rescan();
  }

  test('routes Hub credentials to discovery and downloads', () {
    repository.setHubToken('scoped');
    downloads.setHubToken('scoped');
    verify(() => hub.configureAccess('scoped')).called(1);
    verify(
      () =>
          downloader.configureAccess(origin: HubClient.origin, token: 'scoped'),
    ).called(1);
  });

  test('does not queue a companion for a refused model', () async {
    await repository.start();
    final model = await newQuant();
    final projector = RepoProjector(
      repo: model.repo,
      file: RepoFile(
        path: 'mmproj.gguf',
        url: Uri.parse('https://hf.test/mmproj.gguf'),
        sizeBytes: 400,
      ),
    );
    writeGguf(fileSystem, _newPath);
    final result = await downloads.downloadBundle(model, projector);
    expect(result.model, isA<DownloadTargetOccupied>());
    expect(result.projector, isNull);
    expect(repository.current.downloading, isEmpty);
    expect(repository.current.additionalBytes([model, projector]), 500);
  });

  group('deleteModel', () {
    test('refuses a model found in a folder', () async {
      await repository.start();

      final result = await delete(modelNamed('Beta').id);

      expect((result as DeleteRefusedScanned).root, '/mine');
      expect(fileSystem.file('/mine/b/Beta-Q4_K_M.gguf').existsSync(), isTrue);
    });

    test('refuses a file bestie did not download', () async {
      await repository.start();

      final result = await delete(modelNamed('Loose').id);

      expect(
        (result as DeleteRefusedUntracked).path,
        '/models/Loose-Q4_K_M.gguf',
      );
      expect(fileSystem.file('/models/Loose-Q4_K_M.gguf').existsSync(), isTrue);
    });

    test('removes a downloaded model and its index entry', () async {
      await repository.start();

      final result = await delete(modelNamed('Done').id);

      expect(result, isA<ModelDeleted>());
      expect(fileSystem.file(_donePath).existsSync(), isFalse);
      expect(repository.current.downloaded, isEmpty);
      await settle();
      expect(repository.current.downloaded, isEmpty);
      expect(
        indexes.last.models.map((entry) => entry.displayName),
        isNot(contains('Done')),
      );
    });

    test('is never undone by a scan that started before it', () async {
      await repository.start();
      final doneId = modelNamed('Done').id;
      final rescanning = repository.rescan();
      final seen = <List<String>>[];

      await delete(doneId);
      final listening = repository.library.listen(
        (library) => seen.add(names(library.models)),
      );
      await rescanning;
      await settle();
      await listening.cancel();

      expect(seen, isNotEmpty);
      expect(seen, everyElement(isNot(contains('Done'))));
    });

    test('has nothing to delete for an unknown id', () async {
      await repository.start();

      expect(await delete('nope'), isA<NothingToDelete>());
    });
  });

  group('downloads', () {
    test(
      'queues a pair as separate transfers and remembers the selection',
      () async {
        await repository.start();
        final model = await newQuant();
        final projector = RepoProjector(
          repo: model.repo,
          revision: model.revision,
          file: RepoFile(
            path: 'mmproj-F16.gguf',
            url: Uri.parse('https://hf.test/mmproj-F16.gguf'),
            sizeBytes: 400,
          ),
        );
        final result = await downloads.downloadBundle(model, projector);
        expect(result.model, isA<DownloadAccepted>());
        expect(result.projector, isA<DownloadAccepted>());
        expect(repository.current.downloading.map((d) => d.id), [
          model.downloadId,
          projector.downloadId,
        ]);
        expect(repository.current.additionalBytes([model, projector]), 0);
        await pumpEventQueue();
        expect(downloads.cancel(projector.downloadId), isA<CancelRequested>());
        writeGguf(fileSystem, _newPath, name: 'New');
        await runs.first.settle(const DownloadCompleted());
        await settle();
        final source = modelNamed('New').source as DownloadedSource;
        expect(source.companionId, projector.downloadId);
        expect(
          repository.current.standingOf(model.downloadId),
          DownloadStanding.installed,
        );
      },
    );

    test(
      'installs and deletes a projector independently of the model',
      () async {
        await repository.start();
        const filename = 'mmproj-F16.gguf';
        const path = '/models/org/Done-GGUF/$filename';
        final offer = RepoProjector(
          repo: 'org/Done-GGUF',
          revision: 'abc',
          file: RepoFile(
            path: filename,
            url: Uri.parse('https://hf.test/$filename'),
            sizeBytes: 300,
          ),
        );
        expect(await downloads.download(offer), isA<DownloadAccepted>());
        writeGguf(
          fileSystem,
          path,
          architecture: 'clip',
          name: 'Done',
          extra: {
            'general.type': TestValue.string('mmproj'),
            'clip.has_vision_encoder': TestValue.boolean(value: true),
            'clip.projector_type': TestValue.string('future'),
          },
        );
        await pumpEventQueue();
        await runs.single.settle(const DownloadCompleted());
        await settle();
        final projector = repository.current.projectors.single;
        expect(projector.source, isA<DownloadedSource>());
        expect(
          repository.current.standingOf(offer.downloadId),
          DownloadStanding.installed,
        );
        expect(projector.capabilities.visionArchitecture, 'future');
        expect(indexes.last.models.any((e) => e.path == path), isFalse);
        expect(await delete(projector.id), isA<ModelDeleted>());
        expect(fileSystem.file(path).existsSync(), isFalse);
        expect(fileSystem.file(_donePath).existsSync(), isTrue);
      },
    );

    test('resolves a repo, noting what is already in the library', () async {
      await repository.start();

      final quant = await newQuant();

      expect(
        repository.current.standingOf(quant.downloadId),
        DownloadStanding.available,
      );
      expect(
        quant.files.single.url,
        Uri.parse('https://hf.test/New-Q4_K_M.gguf'),
      );
    });

    test('queues a quant once, however quickly it is asked twice', () async {
      await repository.start();
      final quant = await newQuant();

      final first = downloads.download(quant);
      final second = downloads.download(quant);

      expect(await first, isA<DownloadAccepted>());
      expect(await second, isA<DownloadAlreadyQueued>());
      expect(runs, hasLength(1));
      expect(repository.current.downloading.single.id, _newId);
      expect(
        repository.current.standingOf(quant.downloadId),
        DownloadStanding.queued,
      );
      final job =
          verify(() => downloader.start(captureAny())).captured.single
              as DownloadJob;
      expect(job.directory, '/models/org/New-GGUF');
      expect(job.files.single.sha256, 'feed');
    });

    test("hides a download's files until it lands", () async {
      await repository.start();
      await downloads.download(await newQuant());
      writeGguf(fileSystem, _newPath, name: 'New');

      await repository.rescan();

      expect(names(repository.current.models), isNot(contains('New')));
    });

    test('never replaces a file it did not download', () async {
      writeGguf(fileSystem, _newPath, name: 'Mine');
      await repository.start();

      final result = await downloads.download(await newQuant());

      expect((result as DownloadTargetOccupied).path, _newPath);
      expect(runs, isEmpty);
      expect(
        (modelNamed('Mine').source as UntrackedSource).root,
        '/models',
      );
    });

    test('lists a finished download once a scan finds it', () async {
      await repository.start();
      final quant = await newQuant();
      await downloads.download(quant);
      writeGguf(fileSystem, _newPath, name: 'New');

      await pumpEventQueue();
      await runs.single.settle(const DownloadCompleted());
      await repository.library.firstWhere(
        (library) => library.downloading.isEmpty,
      );

      final source = modelNamed('New').source as DownloadedSource;
      expect(source.downloadId, _newId);
      expect(names(repository.current.downloaded), ['Done', 'New']);
      expect(await downloads.download(quant), isA<DownloadAlreadyQueued>());
    });

    test('keeps a finished download whose model a scan missed', () async {
      await repository.start();
      await downloads.download(await newQuant());

      await pumpEventQueue();
      await runs.single.settle(const DownloadCompleted());
      await settle();

      final download = repository.current.needsAttention.single;
      expect(download.id, _newId);
      expect(
        (download.status as DownloadUnlistedStatus).reason,
        isA<UnlistedFileMissing>(),
      );
    });

    test('pauses, resumes and lists stopped downloads apart', () async {
      await repository.start();
      await downloads.download(await newQuant());

      await pumpEventQueue();
      expect(downloads.cancel(_newId), isA<CancelRequested>());
      await pumpEventQueue();
      await runs.single.settle(const DownloadCancelled());
      await pumpEventQueue();

      expect(repository.current.downloading, isEmpty);
      expect(
        repository.current.needsAttention.single.status,
        isA<DownloadPausedStatus>(),
      );

      expect(await downloads.resume(_newId), isA<ResumeQueued>());
      await pumpEventQueue();

      expect(repository.current.needsAttention, isEmpty);
      expect(runs, hasLength(2));
    });

    test('discards an unfinished download', () async {
      await repository.start();
      await downloads.download(await newQuant());
      await pumpEventQueue();
      runs.single.cancelsWhenAsked();

      final result = await downloads.discardDownload(_newId);

      expect(result, isA<DownloadDiscarded>());
      expect(repository.current.downloading, isEmpty);
    });
  });
}
