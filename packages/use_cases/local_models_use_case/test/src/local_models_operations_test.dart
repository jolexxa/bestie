import 'dart:async';

import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:clock/clock.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/src/local_models_operations.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart'
    show ProviderServerFailed;
import 'package:test/test.dart';

import '../helpers/fixtures.dart';
import '../helpers/repositories.dart';

class _MockConfig extends Mock implements ConfigRepository {}

void main() {
  late Repositories repositories;

  LocalModelsOperations operationsWith({
    ConfigRepository? config,
    String? environmentToken,
    Clock clock = const Clock(),
  }) => LocalModelsOperations(
    environmentToken: environmentToken,
    library: repositories.library,
    downloads: repositories.downloads,
    server: repositories.server,
    providers: repositories.providers,
    config: config ?? repositories.config,
    configKeys: repositories.configKeys,
    modelKey: modelKey,
    providerId: localProviderId,
    agents: repositories.agents,
    platform: repositories.platform,
    clock: clock,
  );

  setUp(() => repositories = Repositories());

  test('saved token wins and clearing it restores the environment', () async {
    final key = repositories.configKeys.huggingFaceToken;
    repositories.config[key.id] = ' first ';
    final ops = operationsWith(environmentToken: 'fallback');
    verify(() => repositories.library.setHubToken('first')).called(1);
    repositories.config[key.id] = 'second';
    await pumpEventQueue();
    verify(() => repositories.library.setHubToken('second')).called(1);
    repositories.config[key.id] = '';
    await pumpEventQueue();
    verify(() => repositories.library.setHubToken('fallback')).called(1);
    expect(key.field.secret, isTrue);
    expect(key.defaultValue(), isEmpty);
    await ops.dispose();
  });

  group('projector switching', () {
    final model = supportedModel(
      resolution: const DetectedProfile(
        ModelProfileId.qwen4exp,
        ModelReasoningNone(),
      ),
    );
    final text = model.indexEntry!;
    final paired = text.copyWith(
      projector: const IndexedProjector(
        id: 'vision',
        file: IndexedFile(path: '/v.gguf', size: 10, modifiedMicros: 1),
      ),
    );
    final published = IndexPublished(
      ModelIndex(version: ModelIndex.currentVersion, models: [text]),
    );

    setUp(() {
      repositories.select('local:${model.id}');
      when(() => repositories.library.current).thenReturn(
        ModelLibrary(
          models: [model],
          pairings: {
            model.id: const ProjectorResolution(
              selection: AutomaticProjector(),
              matches: [],
            ),
          },
        ),
      );
      repositories.reportServer(
        serving(identity: paired.identity, placement: ProjectorPlacement.cpu),
      );
    });

    test(
      'protects the acknowledged and loading files, including at confirmation',
      () async {
        final ops = operationsWith();
        addTearDown(ops.dispose);
        expect(ops.holds('vision'), isTrue);
        expect(ops.holds(model.id), isTrue);
        expect(ops.holds('another'), isFalse);
        repositories.reportServer(
          ServerLoading(localId: model.id, projectorId: 'next', progress: 0.2),
        );
        expect(ops.holds('next'), isTrue);
        expect(ops.holds('vision'), isFalse);
        expect(
          await ops.selectProjector(model.id, const DisabledProjector()),
          isA<PreferenceRejected>(),
        );
        repositories.reportServer(
          ServerFitting(localId: model.id, projectorId: 'next'),
        );
        expect(ops.holds('next'), isTrue);
        expect(ops.use('another'), isA<ModelPickRefused>());
        verifyNever(() => repositories.library.setPreferences(any()));
      },
    );

    test(
      'only reconnects after publication and while all agents are idle',
      () async {
        final ops = operationsWith();
        addTearDown(ops.dispose);
        final pending = Completer<IndexPublicationResult>();
        when(
          () => repositories.library.setPreferences(any()),
        ).thenAnswer((_) => pending.future);
        final selection = ops.selectProjector(
          model.id,
          const DisabledProjector(),
        );
        verifyNever(repositories.providers.reconnect);
        repositories.phase = ConversationPhase.turnInFlight;
        pending.complete(published);
        await selection;
        verifyNever(repositories.providers.reconnect);
        expect(
          await ops.selectProjector(model.id, const DisabledProjector()),
          isA<PreferenceRejected>(),
        );
        repositories.phase = ConversationPhase.idle;
        await ops.selectProjector(model.id, const DisabledProjector());
        verify(repositories.providers.reconnect).called(1);
      },
    );
  });

  test('rejects a profile change for a detected model', () async {
    final model = supportedModel();
    when(
      () => repositories.library.current,
    ).thenReturn(ModelLibrary(models: [model]));
    final operations = operationsWith();
    addTearDown(operations.dispose);
    expect(
      await operations.selectProfile(model.id, ModelProfileId.qwen35),
      isA<PreferenceRejected>(),
    );
    verifyNever(() => repositories.library.setPreferences(any()));
  });

  test(
    'preserves other preferences and retries publication',
    () async {
      final model = supportedModel(
        resolution: const ProfileUnmatched(TemplateUnrecognized('qwen3')),
      );
      repositories.select('local:${model.id}');
      final key = repositories.configKeys.preferences.global;
      final library = repositories.library;
      when(() => library.current).thenReturn(
        ModelLibrary(
          models: [model],
          pairings: {
            model.id: const ProjectorResolution(
              selection: AutomaticProjector(),
              matches: [],
            ),
          },
        ),
      );
      final ops = operationsWith();
      addTearDown(ops.dispose);
      when(
        () => library.setPreferences(any()),
      ).thenAnswer((_) async => const IndexPublicationFailed('quota'));
      expect(
        await ops.selectProfile(model.id, ModelProfileId.qwen3),
        isA<PreferenceRejected>(),
      );
      when(
        () => library.setPreferences(any()),
      ).thenAnswer(
        (_) async => IndexPublished(
          ModelIndex(
            version: ModelIndex.currentVersion,
            models: [model.selecting(ModelProfileId.qwen3).indexEntry!],
          ),
        ),
      );
      expect(
        await ops.selectProfile(model.id, ModelProfileId.qwen3),
        isA<PreferenceChanged>(),
      );
      repositories.reportServer(
        serving(
          identity: model.selecting(ModelProfileId.qwen3).indexEntry!.identity,
        ),
      );
      expect(
        await ops.selectProjector(model.id, const DisabledProjector()),
        isA<PreferenceChanged>(),
      );
      verify(() => repositories.providers.reconnect()).called(1);
      const projector = LocalProjector(
        id: 'ok',
        file: IndexedFile(path: '/v.gguf', size: 10, modifiedMicros: 0),
        displayName: 'test',
        fingerprint: '123',
        source: ScannedSource(root: '/'),
        capabilities: ProjectorCapabilities(hasVisionEncoder: true),
      );
      when(() => library.current).thenReturn(
        ModelLibrary(
          models: [model],
          projectors: const [projector],
          pairings: {
            model.id: const ProjectorResolution(
              selection: DisabledProjector(),
              matches: [UnverifiedProjector(projector)],
            ),
          },
        ),
      );
      final pref = repositories.config.resolve(key)[model.id]!;
      expect(pref.profile, ModelProfileId.qwen3);
      expect(pref.projector, isA<DisabledProjector>());
      expect(
        await ops.selectProjector(model.id, const SelectedProjector('missing')),
        isA<PreferenceRejected>(),
      );
      expect(
        await ops.selectProjector(model.id, const SelectedProjector('ok')),
        isA<PreferenceChanged>(),
      );
      expect(
        await ops.selectProfile(model.id, null),
        isA<PreferenceRejected>(),
      );
      repositories.reportServer(const ServerIdle());
      expect(await ops.selectProfile(model.id, null), isA<PreferenceChanged>());
      expect(
        repositories.config.resolve(key)[model.id]!.projector,
        isA<SelectedProjector>(),
      );
      expect(
        await ops.selectProjector(model.id, const AutomaticProjector()),
        isA<PreferenceChanged>(),
      );
      expect(repositories.config.resolve(key), isEmpty);
    },
  );

  test(
    'read-only settings reject changes without publishing an index',
    () async {
      final config = _MockConfig();
      final keys = repositories.configKeys;
      when(
        () => config.watch(keys.huggingFaceToken.global),
      ).thenAnswer((_) => Stream.value(''));
      when(
        () => config.watch(keys.paths.global),
      ).thenAnswer((_) => Stream.value(const []));
      when(() => config.resolve(keys.huggingFaceToken.global)).thenReturn('');
      when(() => config.resolve(keys.preferences.global)).thenReturn(const {});
      when(() => config.resolve(modelKey.global)).thenReturn('');
      when(() => config.commit(any())).thenReturn(ConfigCommitFailed.readOnly);
      final model = supportedModel(
        resolution: const ProfileUnmatched(TemplateUnrecognized('qwen3')),
      );
      when(
        () => repositories.library.current,
      ).thenReturn(ModelLibrary(models: [model]));
      final ops = operationsWith(config: config);
      addTearDown(ops.dispose);
      expect(
        await ops.selectProfile(model.id, ModelProfileId.qwen3),
        isA<PreferenceRejected>(),
      );
      expect(ops.use(model.id), isA<ModelPickRefused>());
      verifyNever(() => repositories.library.setPreferences(any()));
    },
  );

  test(
    'handles vanished pairings and passes through both queue outcomes',
    () async {
      final ops = operationsWith();
      addTearDown(ops.dispose);
      expect(
        await ops.selectProjector('gone', const DisabledProjector()),
        isA<PreferenceRejected>(),
      );
      final model = repoQuant();
      final projector = RepoProjector(
        repo: model.repo,
        file: RepoFile(
          path: 'mmproj.gguf',
          url: Uri.parse('https://hf.test/mmproj.gguf'),
          sizeBytes: 100,
        ),
      );
      final result = BundleDownloadResult(
        DownloadAccepted(model.downloadId),
        DownloadAlreadyQueued(projector.downloadId),
      );
      when(
        () => repositories.downloads.downloadBundle(model, projector),
      ).thenAnswer((_) async => result);
      expect(await ops.downloadBundle(model, projector), same(result));
    },
  );

  group('library', () {
    test('opens with what the repository has now', () async {
      final operations = operationsWith();
      expect(operations.currentLibrary, same(readyLibrary));
      expect(await operations.library.first, same(readyLibrary));
      await operations.dispose();
    });

    test('redraws at most four times a second, landing the latest', () {
      fakeAsync((async) {
        final operations = operationsWith(
          clock: async.getClock(DateTime(2026)),
        );
        final seen = <ModelLibrary>[];
        operations.library.listen(seen.add);
        async.flushMicrotasks();
        final updates = [
          for (var tick = 0; tick < 40; tick++)
            ModelLibrary(
              status: const LibraryReady(),
              downloading: [
                modelDownload(
                  status: DownloadTransferringStatus(receivedBytes: tick),
                ),
              ],
            ),
        ];
        for (final update in updates) {
          repositories.libraryChanges.add(update);
          async.elapse(const Duration(milliseconds: 25));
        }
        async.elapse(LocalModelsOperations.libraryInterval);
        expect(seen.first, same(readyLibrary));
        expect(seen.length - 1, lessThanOrEqualTo(5));
        expect(seen.last, same(updates.last));
        expect(operations.currentLibrary, same(updates.last));
        unawaited(operations.dispose());
        async.flushMicrotasks();
      });
    });

    test('stops following the repository once disposed', () {
      fakeAsync((async) {
        final operations = operationsWith(
          clock: async.getClock(DateTime(2026)),
        );
        unawaited(operations.dispose());
        async.flushMicrotasks();
        repositories.libraryChanges.add(readyLibrary);
        async.flushTimers();
        expect(repositories.libraryChanges.hasListener, isFalse);
      });
    });
  });

  group('folders', () {
    test('lists the folders the user added, now and as they change', () async {
      repositories.setFolders(['/a']);
      final operations = operationsWith();
      expect(operations.folders, ['/a']);
      final changes = <List<String>>[];
      final subscription = operations.folderChanges.listen(changes.add);
      await pumpEventQueue();
      repositories
        ..setFolders(['/a'])
        ..setFolders(['/a', '/b']);
      await pumpEventQueue();
      expect(changes, [
        ['/a'],
        ['/a', '/b'],
      ]);
      await subscription.cancel();
      await operations.dispose();
    });

    test(
      'rescans when the folders change, but not for the same list',
      () async {
        repositories.setFolders(['/a']);
        final operations = operationsWith();
        await pumpEventQueue();
        verifyNever(() => repositories.library.setFolders(any()));
        repositories.setFolders(['/a']);
        await pumpEventQueue();
        verifyNever(() => repositories.library.setFolders(any()));
        operations.setFolders(['/a', '/b']);
        await pumpEventQueue();
        verify(() => repositories.library.setFolders(['/a', '/b'])).called(1);
        expect(repositories.config[repositories.configKeys.paths.id], [
          '/a',
          '/b',
        ]);
        await operations.dispose();
      },
    );

    test('folderFrom expands ~ and normalizes absolute paths', () async {
      final operations = operationsWith();
      expect(operations.folderFrom('~'), homeDir);
      expect(operations.folderFrom('  ~/models/ '), '$homeDir/models');
      expect(operations.folderFrom(r'~\models'), '$homeDir/models');
      expect(operations.folderFrom('/opt/models/../gguf'), '/opt/gguf');
      expect(operations.folderFrom('models'), isNull);
      expect(operations.folderFrom('~joanna/models'), isNull);
      await operations.dispose();
    });
  });

  group('selected model', () {
    test(
      'protects both files before the server acknowledges loading',
      () async {
        final model = supportedModel();
        const projector = LocalProjector(
          id: 'vision',
          file: IndexedFile(path: '/v.gguf', size: 10, modifiedMicros: 0),
          displayName: 'test',
          fingerprint: '123',
          source: ScannedSource(root: '/'),
          capabilities: ProjectorCapabilities(hasVisionEncoder: true),
        );
        when(() => repositories.library.current).thenReturn(
          ModelLibrary(
            models: [model],
            projectors: const [projector],
            pairings: {
              model.id: const ProjectorResolution(
                selection: SelectedProjector('vision'),
                matches: [UnverifiedProjector(projector)],
                active: projector,
              ),
            },
          ),
        );
        final operations = operationsWith();
        addTearDown(operations.dispose);
        repositories.report(connectingTo(model.id));
        expect(operations.holds(model.id), isTrue);
        expect(operations.holds(projector.id), isTrue);
        expect(operations.holds('unrelated'), isFalse);
        repositories.report(
          failedOn(model.id, const ProviderServerFailed('busy')),
        );
        expect(operations.holds(projector.id), isFalse);
      },
    );

    test('is the local model the app runs on', () async {
      repositories.select('local:qwen3-8b');
      final operations = operationsWith();
      expect(operations.selectedId, 'qwen3-8b');
      await operations.dispose();
    });

    test('is null for a hosted model or none', () async {
      final operations = operationsWith();
      expect(operations.selectedId, isNull);
      repositories.select('openrouter:qwen/qwen3-8b');
      expect(operations.selectedId, isNull);
      await operations.dispose();
    });
  });

  group('model in use', () {
    const failure = ProviderServerFailed('out of memory');

    test('is the local model the app runs or gets ready', () async {
      final operations = operationsWith();
      expect(operations.inUseId, isNull);

      repositories.report(runningOn('qwen3-8b'));
      expect(operations.inUseId, 'qwen3-8b');

      repositories.report(connectingTo('gemma'));
      expect(operations.inUseId, 'gemma');
      await operations.dispose();
    });

    test('is none while the app runs a hosted model or fails', () async {
      final operations = operationsWith();

      repositories.report(runningOn('qwen', providerId: 'openrouter'));
      expect(operations.inUseId, isNull);

      repositories.report(connectingTo('qwen', providerId: 'openrouter'));
      expect(operations.inUseId, isNull);

      repositories.report(failedOn('qwen3-8b', failure));
      expect(operations.inUseId, isNull);
      await operations.dispose();
    });

    test('follows the app, skipping repeats', () async {
      final operations = operationsWith();
      final seen = <String?>[];
      final subscription = operations.inUseIds.listen(seen.add);
      await pumpEventQueue();

      repositories
        ..report(connectingTo('qwen3-8b'))
        ..report(runningOn('qwen3-8b'))
        ..report(failedOn('qwen3-8b', failure));
      await pumpEventQueue();

      expect(seen, [null, 'qwen3-8b', null]);
      await subscription.cancel();
      await operations.dispose();
    });
  });

  test('server follows the built-in server', () async {
    final operations = operationsWith();
    final seen = <BuiltInServerStatus>[];
    final subscription = operations.server.listen(seen.add);
    await pumpEventQueue();
    repositories.reportServer(const ServerIdle());
    await pumpEventQueue();

    expect(seen, [isA<ServerOffline>(), isA<ServerIdle>()]);
    await subscription.cancel();
    await operations.dispose();
  });

  group('use', () {
    test('runs the app on the local model', () async {
      final operations = operationsWith();
      expect(operations.use('qwen3-8b'), isA<ModelPicked>());
      expect(repositories.config[modelKey.id], 'local:qwen3-8b');
      await operations.dispose();
    });

    test('starts the model again when the app is already set to it', () async {
      repositories.select('local:qwen3-8b');
      final operations = operationsWith();

      expect(operations.use('qwen3-8b'), isA<ModelPicked>());

      verify(() => repositories.providers.reconnect()).called(1);
      expect(repositories.config[modelKey.id], 'local:qwen3-8b');
      await operations.dispose();
    });

    test('refuses while a turn is running', () async {
      repositories.phase = ConversationPhase.turnInFlight;
      final operations = operationsWith();
      expect(operations.idle, isFalse);
      expect(
        operations.use('qwen3-8b'),
        isA<ModelPickRefused>().having(
          (refused) => refused.reason,
          'reason',
          'turn in progress',
        ),
      );
      expect(repositories.config[modelKey.id], isNull);
      await operations.dispose();
    });
  });

  test('reads memory and the home folder from the platform', () async {
    final operations = operationsWith();
    expect(operations.memoryBytes, 24 * gigabyte);
    expect(operations.freeMemoryBytes, 18 * gigabyte);
    expect(operations.shorten('$homeDir/models/a.gguf'), '~/models/a.gguf');
    expect(operations.serverLogFile, '~/.bestie/logs/server.log');
    await operations.dispose();
  });

  test('retries the server, loading the chosen local model again', () async {
    repositories.select('local:qwen3-8b');
    final operations = operationsWith()..retryServer();

    verifyInOrder([
      () => repositories.server.start(),
      () => repositories.providers.reconnect(),
    ]);
    verifyNever(() => repositories.library.rescan());
    await operations.dispose();
  });

  test('retries the server alone while the app runs elsewhere', () async {
    repositories.select('openrouter:qwen/qwen3-8b');
    final operations = operationsWith()..retryServer();

    verify(() => repositories.server.start()).called(1);
    verifyNever(() => repositories.providers.reconnect());
    await operations.dispose();
  });

  test(
    'retrying the server refreshes a previously busy download ledger',
    () async {
      when(() => repositories.library.current).thenReturn(
        const ModelLibrary(
          status: LibraryReady(),
          downloadsStatus: DownloadsManagedElsewhere(),
        ),
      );
      when(() => repositories.library.rescan()).thenAnswer((_) async {});
      final operations = operationsWith()..retryServer();

      verify(() => repositories.server.start()).called(1);
      verify(repositories.downloads.restore).called(1);
      verify(() => repositories.library.rescan()).called(1);
      await operations.dispose();
    },
  );

  test('hands library operations to the repository', () async {
    final library = repositories.library;
    final quant = repoQuant();
    const searched = RepoSearchSucceeded([gemmaRepo]);
    const resolved = RepoNotFound(repo: 'a/b');
    when(() => library.searchRepos('gemma')).thenAnswer((_) async => searched);
    when(() => library.resolveRepo('a/b')).thenAnswer((_) async => resolved);
    when(
      () => repositories.downloads.download(quant),
    ).thenAnswer((_) async => const DownloadAccepted('d'));
    when(
      () => repositories.downloads.cancel('d'),
    ).thenReturn(const CancelRequested());
    when(
      () => repositories.downloads.resume('d'),
    ).thenAnswer((_) async => const ResumeQueued());
    when(
      () => repositories.downloads.discardDownload('d'),
    ).thenAnswer((_) async => const NothingToDiscard());
    when(
      () => repositories.downloads.deleteModel(null),
    ).thenAnswer((_) async => const NothingToDelete());
    final operations = operationsWith();

    await operations.start();
    verify(library.start).called(1);
    verify(repositories.downloads.restore).called(1);
    expect(await operations.search('gemma'), same(searched));
    expect(await operations.resolve('a/b'), same(resolved));
    expect(await operations.download(quant), isA<DownloadAccepted>());
    expect(operations.cancel('d'), isA<CancelRequested>());
    expect(await operations.resume('d'), isA<ResumeQueued>());
    expect(await operations.discard('d'), isA<NothingToDiscard>());
    expect(await operations.delete('m'), isA<NothingToDelete>());
    await operations.dispose();
  });
}
