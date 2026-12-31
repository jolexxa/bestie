import 'dart:async';

import 'package:file/memory.dart';
import 'package:gguf_io/testing.dart';
import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

class _MockHub extends Mock implements HubClient {}

class _MockIndexStore extends Mock implements ModelIndexStore {}

const _doneId = 'org/Done-GGUF:Done-Q4_K_M.gguf';
const _donePath = '/models/org/Done-GGUF/Done-Q4_K_M.gguf';

/// Makes the next scan throw while `/boom` exists.
const _boom = '/boom';

/// A file system whose scans throw while [_boom] exists.
MemoryFileSystem _failingScansWhileBoom() {
  late final MemoryFileSystem system;
  return system = MemoryFileSystem.test(
    opHandle: (path, operation) {
      if (operation == FileSystemOp.open &&
          path.endsWith('Beta-Q4_K_M.gguf') &&
          system.file(_boom).existsSync()) {
        throw StateError('disk gone');
      }
    },
  );
}

void main() {
  late ModelDownloads downloads;
  late _MockHub hub;
  late _MockIndexStore indexStore;
  late MemoryFileSystem fileSystem;
  late List<ModelIndex> indexes;
  late LocalModelsRepository repository;

  setUpAll(() {
    registerFallbackValue(const ModelIndex(version: 1, models: []));
    registerFallbackValue(RepoId.tryParse('a/b'));
  });

  setUp(() {
    hub = _MockHub();
    indexStore = _MockIndexStore();
    fileSystem = _failingScansWhileBoom();
    indexes = [];
    when(() => indexStore.write(any())).thenAnswer((invocation) async {
      indexes.add(invocation.positionalArguments.single as ModelIndex);
      return const StoreWritten();
    });
    downloads = ModelDownloads()
      ..publish(
        const ModelDownloadSnapshot(
          status: DownloadsReady(),
          downloadedSources: {
            _donePath: DownloadedSource(
              downloadId: _doneId,
              repo: 'org/Done-GGUF',
              revision: 'abc',
              file: 'Done-Q4_K_M.gguf',
            ),
          },
        ),
        const DownloadsUpdated(),
      )
      ..initialized(const LedgerRestored());
    addTearDown(downloads.dispose);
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

    repository = LocalModelsRepository(
      modelsDir: '/models/',
      folders: ['/mine/./'],
      hub: hub,
      downloads: downloads,
      indexStore: indexStore,
      fileSystem: fileSystem,
    );
  });

  tearDown(() => repository.dispose());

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

  test('publishes manual profiles and restores detection on clear', () async {
    await repository.start();
    final id = modelNamed('Aardvark').id;
    final known = modelNamed('Done').id;
    await repository.setPreferences({
      for (final key in [id, known])
        key: const LocalModelPreferences(profile: ModelProfileId.qwen4exp),
    });
    expect(
      indexes.last.models.singleWhere((e) => e.localId == id).profileId,
      ModelProfileId.qwen4exp,
    );
    expect(
      indexes.last.models.singleWhere((e) => e.localId == known).profileId,
      ModelProfileId.qwen3,
    );
    await repository.setPreferences({});
    expect(indexes.last.models.any((e) => e.localId == id), isFalse);
  });

  test('retries publishing the saved profile after an index failure', () async {
    await repository.start();
    final prefs = {
      modelNamed('Aardvark').id: const LocalModelPreferences(
        profile: ModelProfileId.qwen35,
      ),
    };
    when(
      () => indexStore.write(any()),
    ).thenAnswer((_) async => const StoreWriteFailed('full'));
    expect(
      await repository.setPreferences(prefs),
      isA<IndexPublicationFailed>(),
    );
    when(
      () => indexStore.write(any()),
    ).thenAnswer((_) async => const StoreWritten());
    expect(await repository.setPreferences(prefs), isA<IndexPublished>());
  });

  test('routes Hub credentials to discovery', () {
    repository.setHubToken('scoped');
    verify(() => hub.configureAccess('scoped')).called(1);
  });

  test('keeps malformed files visible without publishing them', () async {
    writeGguf(fileSystem, '/mine/damaged.gguf', architecture: null);
    await repository.start();
    expect(
      repository.current.models.whereType<UnsupportedModel>(),
      hasLength(1),
    );
    expect(
      indexes.last.models.any((entry) => entry.path == '/mine/damaged.gguf'),
      isFalse,
    );
  });

  group('searchRepos', () {
    test('asks the Hub for GGUF repos, twenty at a time', () async {
      when(
        () => hub.searchModels(
          search: any(named: 'search'),
          filter: any(named: 'filter'),
          sort: any(named: 'sort'),
          direction: any(named: 'direction'),
          limit: any(named: 'limit'),
          expand: any(named: 'expand'),
        ),
      ).thenAnswer(
        (_) async => const HfSearchSucceeded(
          PaginatedResponse(items: [HfModel(id: 'org/Found-GGUF')]),
        ),
      );

      final result = await repository.searchRepos('found');

      expect(
        (result as RepoSearchSucceeded).repos.single.repo,
        'org/Found-GGUF',
      );
      verify(
        () => hub.searchModels(
          search: 'found',
          filter: 'gguf',
          sort: 'downloads',
          direction: SortDirection.descending,
          limit: 20,
          expand: any(named: 'expand'),
        ),
      ).called(1);
    });
  });

  group('start', () {
    test('opens loading rather than empty', () {
      expect(repository.current.status, isA<LibraryLoading>());
      expect(repository.current.downloadsStatus, isA<DownloadsStarting>());
    });

    test('lists downloaded models apart from those found', () async {
      expect(await repository.start(), isA<LedgerRestored>());

      final library = repository.current;
      expect(library.status, isA<LibraryReady>());
      expect(library.downloadsStatus, isA<DownloadsReady>());
      expect(names(library.downloaded), ['Done']);
      expect(names(library.inFolders), ['alpha', 'Beta', 'Loose', 'Aardvark']);
      expect(library.scanning, isFalse);
      final done = library.downloaded.single.source as DownloadedSource;
      expect(done.downloadId, _doneId);
      expect(done.repo, 'org/Done-GGUF');
      expect((modelNamed('Beta').source as ScannedSource).root, '/mine');
    });

    test('marks what sits in the models folder unasked as untracked', () async {
      await repository.start();

      expect(
        (modelNamed('Loose').source as UntrackedSource).root,
        '/models',
      );
    });

    test('shows the scan while it runs', () async {
      final scanning = <bool>[];
      repository.library.listen((library) => scanning.add(library.scanning));

      await repository.start();
      await pumpEventQueue();

      expect(scanning, containsAllInOrder([false, true, false]));
    });

    test('indexes every runnable model', () async {
      await repository.start();

      final index = indexes.single;
      expect(index.version, ModelIndex.currentVersion);
      expect(
        index.models.map((entry) => entry.displayName),
        ['alpha', 'Beta', 'Done', 'Loose'],
      );
    });

    test('lists one copy of a file found twice, the download first', () async {
      fileSystem.directory('/mine/c').createSync();
      fileSystem.directory('/mine/z').createSync();
      fileSystem.file(_donePath).copySync('/mine/c/Done-Q4_K_M.gguf');
      fileSystem
          .file('/mine/b/Beta-Q4_K_M.gguf')
          .copySync(
            '/mine/z/Beta-Q4_K_M.gguf',
          );

      await repository.start();

      expect(names(repository.current.downloaded), ['Done']);
      expect(names(repository.current.inFolders), [
        'alpha',
        'Beta',
        'Loose',
        'Aardvark',
      ]);
      expect(
        modelNamed('Beta').path,
        '/mine/b/Beta-Q4_K_M.gguf',
      );
    });

    test('says why a scan failed, keeping what it had', () async {
      await repository.start();
      fileSystem
          .file('/mine/b/Beta-Q4_K_M.gguf')
          .setLastModifiedSync(DateTime(2027));
      fileSystem.file(_boom).createSync();

      await repository.rescan();

      final library = repository.current;
      expect(
        (library.status as LibraryScanFailed).error,
        contains('disk gone'),
      );
      expect(names(library.downloaded), ['Done']);

      fileSystem.file(_boom).deleteSync();
      await repository.rescan();

      expect(repository.current.status, isA<LibraryReady>());
    });

    test('says when the ledger could not be read', () async {
      downloads.publish(
        const ModelDownloadSnapshot(
          status: DownloadsLedgerUnreadable('locked'),
        ),
        const DownloadsUpdated(),
      );
      await repository.start();

      expect(
        repository.current.downloadsStatus,
        isA<DownloadsLedgerUnreadable>(),
      );
      expect(
        (modelNamed('Done').source as UntrackedSource).root,
        '/models',
      );
    });
  });

  group('index', () {
    test(
      'headless scans skip an unfinished download with a valid header',
      () async {
        writeGguf(
          fileSystem,
          '/models/org/model-GGUF/model-Q4_K_M.gguf',
          name: 'Partial',
        );
        downloads.publish(
          const ModelDownloadSnapshot(
            queuedPaths: {'/models/org/model-GGUF/model-Q4_K_M.gguf'},
          ),
          const DownloadsUpdated(),
        );
        final result = await repository.prepareIndex() as IndexPublished;
        expect(
          result.index.models.map((entry) => entry.displayName),
          isNot(contains('Partial')),
        );
      },
    );

    test('cannot report publication before a scan', () async {
      expect(
        await repository.setPreferences({}),
        isA<IndexPublicationFailed>(),
      );
      expect(indexes, isEmpty);
    });

    test(
      'headless startup reads provenance without running downloads',
      () async {
        final publication = await repository.prepareIndex() as IndexPublished;
        expect(publication.index, indexes.single);
        expect(modelNamed('Done').source, isA<DownloadedSource>());
      },
    );

    test('a superseded write never grants permission to load', () async {
      await repository.start();
      final id = modelNamed('Aardvark').id;
      final pending = Completer<StoreWriteResult>();
      when(() => indexStore.write(any())).thenAnswer((_) => pending.future);
      final initial = repository.setPreferences({
        id: const LocalModelPreferences(profile: ModelProfileId.qwen4exp),
      });
      await pumpEventQueue();
      final read = repository.publications.first;
      final next = repository.setPreferences({});
      pending.complete(const StoreWritten());
      expect(await initial, isA<IndexPublicationFailed>());
      expect(await read, same(await next));
      expect(
        (await read as IndexPublished).index.models.any((e) => e.localId == id),
        isFalse,
      );
    });

    test('does not mistake a failed scan for a published revision', () async {
      fileSystem.file(_boom).createSync();
      final outcome = await repository.prepareIndex();
      expect(outcome, isA<IndexPublicationFailed>());
      expect(await repository.publications.first, same(outcome));
      expect(indexes, isEmpty);
    });

    test('publishes the resolved projector only for image profiles', () async {
      const path = '/models/mmproj-test.gguf';
      writeGguf(
        fileSystem,
        path,
        architecture: 'clip',
        extra: {'general.type': TestValue.string('mmproj')},
      );
      await repository.start();
      final id = modelNamed('Aardvark').id;
      final projector = repository.current.projectors.single;
      ModelIndexEntry entry() =>
          indexes.last.models.singleWhere((e) => e.localId == id);
      Future<IndexPublicationResult> choose(ProjectorSelection selection) =>
          repository.setPreferences({
            id: LocalModelPreferences(
              profile: ModelProfileId.qwen4exp,
              projector: selection,
            ),
            modelNamed('Done').id: LocalModelPreferences(projector: selection),
          });

      await choose(SelectedProjector(projector.id));
      final first = entry().identity;
      expect(first.projector?.id, projector.id);
      expect(entry().projector?.file.path, path);
      expect(projector.sizeBytes, fileSystem.file(path).lengthSync());
      expect(
        indexes.last.models
            .singleWhere((e) => e.displayName == 'Done')
            .projector,
        isNull,
      );

      fileSystem.file(path).setLastModifiedSync(DateTime(2027));
      await repository.rescan();
      expect(entry().identity.projector?.id, projector.id);
      expect(entry().identity, isNot(first));
      await choose(const DisabledProjector());
      expect(entry().projector, isNull);
      expect(entry().unavailableProjectorId, isNull);
      await choose(const SelectedProjector('gone'));
      expect(entry().unavailableProjectorId, 'gone');
    });
    test('is not written before the first scan lands', () async {
      repository.setReasoningOverrides(const {});
      await pumpEventQueue();

      verifyNever(() => indexStore.write(any()));
    });

    test('is written only when it changes', () async {
      await repository.start();
      await repository.rescan();

      expect(indexes, hasLength(1));
    });

    test('is written again after a failed write', () async {
      when(() => indexStore.write(any())).thenAnswer(
        (_) async => const StoreWriteFailed('disk full'),
      );
      await repository.start();
      when(() => indexStore.write(any())).thenAnswer((invocation) async {
        indexes.add(invocation.positionalArguments.single as ModelIndex);
        return const StoreWritten();
      });

      await repository.rescan();

      expect(indexes, hasLength(1));
    });
  });

  test('applies the reasoning the user chose', () async {
    await repository.start();
    final beta = modelNamed('Beta') as ValidModel;

    repository.setReasoningOverrides({beta.id: const ModelReasoningNone()});
    await repository.rescan();

    final overridden = modelNamed('Beta') as ValidModel;
    expect(overridden.reasoning, const ModelReasoningNone());
    expect(overridden.detectedReasoning, const ModelReasoningToggle());
    expect(
      indexes.last.models
          .singleWhere((entry) => entry.localId == beta.id)
          .reasoning,
      const ModelReasoningNone(),
    );
  });

  test('scans the folders it is given', () async {
    await repository.start();
    writeGguf(fileSystem, '/other/Gamma-Q4_K_M.gguf', name: 'Gamma');

    await repository.setFolders(['/other']);

    expect(names(repository.current.inFolders), ['Gamma', 'Loose']);
  });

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

  test(
    'the transfer feed drives progress, attention and final rescans',
    () async {
      await repository.start();
      downloads.publish(
        const ModelDownloadSnapshot(
          status: DownloadsReady(),
          downloads: [
            ModelDownload(
              id: 'first',
              repo: 'org/name',
              quant: 'q4',
              totalBytes: 5,
              status: DownloadInstallingStatus(),
            ),
            ModelDownload(
              id: 'second',
              repo: 'org/name',
              quant: 'q8',
              totalBytes: 20,
              status: DownloadUnlistedStatus(UnlistedScanFailed('denied')),
            ),
          ],
        ),
        const DownloadsUpdated(),
      );
      expect(repository.current.downloading.single.id, 'first');
      expect(repository.current.needsAttention.single.id, 'second');
      final listed = downloads.listings.first;
      writeGguf(fileSystem, '/models/Latest.gguf', name: 'Latest');
      downloads.publish(
        const ModelDownloadSnapshot(status: DownloadsReady()),
        const DownloadFinished('first'),
      );
      expect(
        (await listed as ModelsListed).paths,
        contains('/models/Latest.gguf'),
      );
      expect(repository.current.downloading, isEmpty);
    },
  );

  test(
    'a confirmed deletion removes the model from current and future scans',
    () async {
      await repository.start();
      final id = modelNamed('Done').id;
      expect(repository.current.assetById(id)?.path, _donePath);
      fileSystem.file(_donePath).deleteSync();
      repository.deleted(id);
      expect(repository.current.assetById(id), isNull);
      await repository.rescan();
      expect(repository.current.assetById(id), isNull);
    },
  );

  test('closes the library on dispose', () async {
    await repository.start();
    final done = expectLater(repository.library, emitsThrough(emitsDone));

    await repository.dispose();

    await done;
  });
}
