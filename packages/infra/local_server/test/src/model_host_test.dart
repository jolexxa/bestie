import 'dart:async';

import 'package:file/memory.dart';
import 'package:local_server/local_server.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:server_lifecycle/server_lifecycle.dart' show ProcessLock;
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../helpers/index.dart';
import '../helpers/mocks.dart';

const _indexPath = '/bestie/models/index.json';

class _Lock extends Mock implements ProcessLock {}

void main() {
  ProcessLock? lock;
  late MemoryFileSystem fileSystem;
  late MockModelEngine engine;
  late ModelHost host;
  late List<ModelStatus> statuses;

  setUpAll(() {
    registerFallbackValue(
      const ModelEngineRequest(
        entry: qwenEntry,
        maxAgents: 1,
        kvCacheType: KvCacheType.q8_0,
      ),
    );
  });

  setUp(() {
    lock = _Lock();
    fileSystem = MemoryFileSystem.test();
    writeIndex(fileSystem, _indexPath, [qwenEntry, gemmaEntry]);
    engine = MockModelEngine();
    host = ModelHost(
      gpu: GpuLedger(
        fileSystem.file('/gpu'),
        () => 'token',
        acquire: (_) => lock,
      ),
      engine: engine,
      index: ModelIndexReader(fileSystem: fileSystem, path: _indexPath),
    );
    statuses = [];
    host.statusChanges.listen(statuses.add);
  });

  void engineLoads(List<ModelEngineEvent> events) {
    when(
      () => engine.load(any()),
    ).thenAnswer((_) => Stream.fromIterable(events));
  }

  group('GPU reservations', () {
    const reserve = ReserveGpu(id: 1, maxSnapshotBytes: 1024);
    const release = ReturnGpu(id: 1);
    const first = ToolCallIdentity(
      conversationId: 'one',
      agentId: 'worker',
      responseId: 'r1',
      callId: 'a',
    );
    const second = ToolCallIdentity(
      conversationId: 'two',
      agentId: 'worker',
      responseId: 'r1',
      callId: 'a',
    );
    ModelHost restart() => ModelHost(
      gpu: GpuLedger(
        fileSystem.file('/gpu'),
        () => 'new-token',
        acquire: (_) => lock,
      ),
      engine: engine,
      index: ModelIndexReader(fileSystem: fileSystem, path: _indexPath),
    );

    test(
      'a crash during call two blocks conflicting use across restarts',
      () async {
        const bind = BindGpuCall(id: 1, identity: first);
        const unbind = ReleaseGpuCall(id: 1, identity: first);
        const next = BindGpuCall(id: 1, identity: second);
        const recover = RecoverGpu(id: 2, token: 'token');
        expect(await host.control(bind), isA<GpuRefused>());
        expect(await host.control(reserve), isA<GpuReserved>());
        expect(await host.control(bind), isA<GpuCallRecorded>());
        expect(await host.control(next), isA<GpuRefused>());
        expect(await host.control(unbind), isA<GpuCallRecorded>());
        expect(await host.control(next), isA<GpuCallRecorded>());
        expect(await host.control(unbind), isA<GpuRefused>());
        expect(await host.control(recover), isA<GpuRefused>());
        expect(await host.control(release), isA<GpuRecoveryRequired>());
        await host.ownerLeft();
        expect((host.gpuBlock! as GpuHold).identity, second);
        expect(await host.unload(), isTrue);
        expect(await host.control(reserve), isA<GpuRecoveryRequired>());
        final fresh = restart();
        expect(
          fresh.gpuBlock,
          const GpuHold(token: 'token', identity: second),
        );
        expect(
          await fresh.load(
            ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
          ),
          isA<ModelLoadRejected>(),
        );
        expect(await fresh.control(reserve), isA<GpuRecoveryRequired>());
        expect(
          await fresh.control(const RecoverGpu(id: 2, token: 'stale')),
          isA<GpuRefused>(),
        );
        lock = null;
        expect(fresh.gpuBlock, isA<GpuStateUnreadable>());
        expect(await fresh.control(recover), isA<GpuRefused>());
        lock = _Lock();
        expect(await fresh.control(recover), isA<GpuReturned>());
        expect(await fresh.control(reserve), isA<GpuReserved>());
        expect(await fresh.control(next), isA<GpuCallRecorded>());
        expect(await restart().control(recover), isA<GpuRefused>());
      },
    );

    test('cannot launch a call until binding persists', () async {
      expect(await host.control(reserve), isA<GpuReserved>());
      fileSystem.directory('/gpu.token').createSync();
      expect(
        await host.control(const BindGpuCall(id: 1, identity: first)),
        isA<GpuRecoveryRequired>(),
      );
      expect(await host.admission!, isFalse);
    });

    test('a failed return stays blocked', () async {
      expect(await host.control(reserve), isA<GpuReserved>());
      fileSystem.file('/gpu').deleteSync();
      expect(await host.control(release), isA<GpuRecoveryRequired>());
      expect(await host.control(reserve), isA<GpuRecoveryRequired>());
    });

    test('a restart between calls has no outstanding work', () async {
      await host.control(reserve);
      expect(await restart().control(reserve), isA<GpuReserved>());
    });

    test(
      'failed writes and unreadable records keep admission closed',
      () async {
        fileSystem.directory('/gpu.token').createSync();
        expect(await host.control(reserve), isA<GpuRefused>());
        fileSystem.file('/gpu').writeAsStringSync('torn');
        expect(await restart().control(reserve), isA<GpuRecoveryRequired>());
        fileSystem
            .file('/gpu')
            .writeAsStringSync(
              const GpuHold(token: ';bad', identity: first).toJson(),
            );
        expect(restart().gpuBlock, isA<GpuStateUnreadable>());
        fileSystem.file('/gpu').deleteSync();
        fileSystem.directory('/gpu').createSync();
        expect(await restart().control(reserve), isA<GpuRecoveryRequired>());
      },
    );

    late MockLoadedModel model;
    Future<void> serve() async {
      model = MockLoadedModel.serving(contextSize: 8192, maxAgents: 3);
      engineLoads([ModelEngineLoaded(model: model)]);
      when(
        () => model.suspend(maxBytes: 1024),
      ).thenAnswer((_) async => const ModelEvicted(42));
      when(model.restore).thenAnswer((_) async => const ModelRestored());
      await host.load(
        ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 3),
      );
    }

    test(
      'blocks competing operations without losing the hosted model',
      () async {
        await serve();
        final before = host.hosted;
        statuses.clear();
        expect(
          await host.control(reserve),
          const GpuReserved(id: 1, snapshotBytes: 42),
        );
        final ready = host.admission!;
        expect(await host.control(reserve), isA<GpuRefused>());
        expect(await host.control(const ReturnGpu(id: 2)), isA<GpuRefused>());
        expect(
          await host.load(
            ModelLoadRequest(identity: gemmaEntry.identity, maxAgents: 1),
          ),
          isA<ModelLoadRejected>(),
        );
        expect(await host.unload(), isFalse);
        expect(await host.control(release), const GpuReturned(id: 1));
        expect(await ready, isTrue);
        expect(host.hosted, same(before));
        expect(statuses, isEmpty);
        verifyNever(model.unload);
        verify(model.restore).called(1);
      },
    );

    test('reserves an empty server without starting a model', () async {
      expect(
        await host.control(reserve),
        const GpuReserved(id: 1, snapshotBytes: 0),
      );
      expect(await host.control(release), isA<GpuReturned>());
      await host.dispose();
      expect(await host.control(reserve), isA<GpuRefused>());
    });

    test(
      'refusal opens admission and a release failure requires recovery',
      () async {
        await serve();
        when(
          () => model.suspend(maxBytes: 1024),
        ).thenAnswer((_) async => const EvictionRefused('budget'));
        expect(await host.control(reserve), isA<GpuRefused>());
        expect(host.admission, isNull);
        when(
          () => model.suspend(maxBytes: 1024),
        ).thenAnswer((_) async => const EvictionFailed('release'));
        expect(await host.control(reserve), isA<GpuRecoveryRequired>());
        expect(await host.admission, isFalse);
        expect(await host.unload(), isTrue);
        verify(model.unload).called(1);
      },
    );

    test('keeps a failed restoration available for explicit retry', () async {
      await serve();
      await host.control(reserve);
      when(model.restore).thenAnswer((_) async => const RestoreFailed('oom'));
      expect(await host.control(release), isA<GpuRecoveryRequired>());
      expect(await host.admission, isFalse);
      when(model.restore).thenAnswer((_) async => const ModelRestored());
      expect(await host.control(release), isA<GpuReturned>());
      expect(host.admission, isNull);
    });

    test('a lost GPU job fails waiting inference without reloading', () async {
      await serve();
      await host.control(reserve);
      expect(
        await host.control(const ReturnGpu(id: 1, confirmed: false)),
        isA<GpuRecoveryRequired>(),
      );
      expect(await host.admission, isFalse);
      verifyNever(model.restore);
    });

    test('never restores a snapshot into replaced weights', () async {
      await serve();
      await host.control(reserve);
      fileSystem.file(qwenEntry.path).deleteSync();
      expect(await host.control(release), isA<GpuRecoveryRequired>());
      verifyNever(model.restore);
      await host.ownerLeft();
      verify(model.unload).called(1);
    });
  });

  test('rejects a stale profile before loading', () async {
    final result = await host.load(
      ModelLoadRequest(
        identity: qwenEntry.identity.copyWith(profileId: ModelProfileId.gemma4),
        maxAgents: 1,
      ),
    );
    expect(
      result,
      isA<ModelLoadRejected>().having(
        (r) => r.reason,
        'reason',
        ModelLoadRejection.invalidRequest,
      ),
    );
    verifyNever(() => engine.load(any()));
  });

  test('rejects a changed pair without evicting the serving model', () async {
    final model = MockLoadedModel.serving(contextSize: 8192, maxAgents: 3);
    engineLoads([ModelEngineLoaded(model: model)]);
    final original = ModelLoadRequest(
      identity: qwenEntry.identity,
      maxAgents: 3,
    );
    await host.load(original);
    const file = IndexedFile(
      path: '/models/mmproj.gguf',
      size: 5,
      modifiedMicros: 0,
    );
    final paired = qwenEntry.copyWith(
      profileId: ModelProfileId.qwen4exp,
      projector: const IndexedProjector(id: 'projector', file: file),
    );
    writeIndex(fileSystem, _indexPath, [paired]);
    final request = original.copyWith(identity: paired.identity);
    expect(await host.load(original), isA<ModelLoadRejected>());
    fileSystem.file(file.path).setLastModifiedSync(DateTime(2027));
    expect(await host.load(request), isA<ModelLoadRejected>());
    writeIndex(fileSystem, _indexPath, [
      qwenEntry.copyWith(unavailableProjectorId: 'missing'),
    ]);
    expect(await host.load(original), isA<ModelLoadRejected>());
    expect(host.hosted?.model, same(model));
    verifyNever(model.unload);
    verify(() => engine.load(any())).called(1);
  });

  test(
    'loads the projector from the verified index and acknowledges the pair',
    () async {
      final paired = qwenEntry.copyWith(
        profileId: ModelProfileId.qwen4exp,
        projector: const IndexedProjector(
          id: 'vision',
          file: IndexedFile(path: '/vision.gguf', size: 5, modifiedMicros: 0),
        ),
      );
      writeIndex(fileSystem, _indexPath, [paired]);
      final model = MockLoadedModel.serving(contextSize: 8192, maxAgents: 1);
      when(() => model.placement).thenReturn(ProjectorPlacement.gpu);
      engineLoads([ModelEngineLoaded(model: model)]);
      final loaded =
          await host.load(
                ModelLoadRequest(identity: paired.identity, maxAgents: 1),
              )
              as ModelLoadSucceeded;
      expect(loaded.ready.identity, paired.identity);
      expect(loaded.ready.supportsImages, isTrue);
      expect(loaded.ready.placement, ProjectorPlacement.gpu);
      expect((statuses.first as ModelFitting).projectorId, 'vision');
      final request =
          verify(() => engine.load(captureAny())).captured.single
              as ModelEngineRequest;
      expect(request.projectorPath, '/vision.gguf');
    },
  );

  test('starts unloaded', () {
    expect(host.status, isA<ModelUnloaded>());
    expect(host.hosted, isNull);
  });

  test('loads a model, reporting each stage', () async {
    final model = MockLoadedModel.serving(contextSize: 8192, maxAgents: 3);
    engineLoads([
      const ModelEngineFitted(contextSize: 8192),
      const ModelEngineProgressed(progress: 0.004),
      const ModelEngineProgressed(progress: 0.5),
      const ModelEngineProgressed(progress: 0.505),
      const ModelEngineProgressed(progress: 1),
      ModelEngineLoaded(model: model),
    ]);

    final outcome = await host.load(
      ModelLoadRequest(
        identity: qwenEntry.identity,
        maxAgents: 3,
        contextCap: 9000,
        kvCacheType: KvCacheType.q4_0,
      ),
    );

    expect(
      (outcome as ModelLoadSucceeded).ready,
      ModelReady(
        identity: qwenEntry.identity,
        contextSize: 8192,
        maxAgents: 3,
        deviceBytes: 1234,
      ),
    );
    expect(statuses, [
      const ModelFitting(localId: 'qwen3-1.7b'),
      const ModelLoading(localId: 'qwen3-1.7b', progress: 0),
      const ModelLoading(localId: 'qwen3-1.7b', progress: 0.5),
      const ModelLoading(localId: 'qwen3-1.7b', progress: 1),
      outcome.ready,
    ]);
    expect(host.status, outcome.ready);
    expect(host.hosted?.entry, qwenEntry);
    expect(host.hosted?.model, same(model));
    final request =
        verify(() => engine.load(captureAny())).captured.single
            as ModelEngineRequest;
    expect(request.entry, qwenEntry);
    expect(request.maxAgents, 3);
    expect(request.contextCap, 9000);
    expect(request.kvCacheType, KvCacheType.q4_0);
  });

  test('refuses fewer than one agent', () async {
    expect(
      await host.load(
        ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 0),
      ),
      isA<ModelLoadRejected>().having(
        (rejected) => rejected.reason,
        'reason',
        ModelLoadRejection.invalidRequest,
      ),
    );
  });

  test('refuses a context cap below one', () async {
    expect(
      await host.load(
        ModelLoadRequest(
          identity: qwenEntry.identity,
          maxAgents: 1,
          contextCap: 0,
        ),
      ),
      isA<ModelLoadRejected>()
          .having(
            (rejected) => rejected.reason,
            'reason',
            ModelLoadRejection.invalidRequest,
          )
          .having(
            (rejected) => rejected.message,
            'message',
            'context_cap must be at least 1.',
          ),
    );
    verifyNever(() => engine.load(any()));
  });

  test('refuses a model the index does not list', () async {
    expect(
      await host.load(
        ModelLoadRequest(
          identity: qwenEntry.identity.copyWith(localId: 'nope'),
          maxAgents: 1,
        ),
      ),
      isA<ModelLoadRejected>().having(
        (rejected) => rejected.reason,
        'reason',
        ModelLoadRejection.unknownModel,
      ),
    );
  });

  test('refuses every model while no index exists', () async {
    fileSystem.file(_indexPath).deleteSync();

    expect(
      await host.load(
        ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
      ),
      isA<ModelLoadRejected>().having(
        (rejected) => rejected.reason,
        'reason',
        ModelLoadRejection.unknownModel,
      ),
    );
  });

  test('refuses to load from an unreadable index', () async {
    fileSystem.file(_indexPath).writeAsStringSync('{');

    expect(
      await host.load(
        ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
      ),
      isA<ModelLoadRejected>().having(
        (rejected) => rejected.reason,
        'reason',
        ModelLoadRejection.indexUnreadable,
      ),
    );
    verifyNever(() => engine.load(any()));
  });

  test('reports an engine failure', () async {
    engineLoads([const ModelEngineFailed(reason: 'out of memory')]);

    final outcome = await host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );

    expect(
      outcome,
      isA<ModelLoadFailed>().having(
        (failed) => failed.reason,
        'reason',
        'out of memory',
      ),
    );
    expect(
      host.status,
      ModelFailed(identity: qwenEntry.identity, reason: 'out of memory'),
    );
    expect(host.hosted, isNull);
  });

  test('fails when the engine stops without a model', () async {
    engineLoads(const []);

    expect(
      await host.load(
        ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
      ),
      isA<ModelLoadFailed>(),
    );
  });

  test('reports an engine that breaks while loading', () async {
    when(() => engine.load(any())).thenAnswer(
      (_) => Stream.error(StateError('native crash')),
    );

    final outcome = await host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );

    expect(
      outcome,
      isA<ModelLoadFailed>().having(
        (failed) => failed.reason,
        'reason',
        contains('native crash'),
      ),
    );
    expect(host.status, isA<ModelFailed>());
  });

  test('reports an engine that refuses to start a load', () async {
    when(() => engine.load(any())).thenThrow(StateError('no engine'));

    expect(
      await host.load(
        ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
      ),
      isA<ModelLoadFailed>().having(
        (failed) => failed.reason,
        'reason',
        contains('no engine'),
      ),
    );
  });

  test('an unload that breaks does not hold up the next load', () async {
    final broken = MockLoadedModel.serving(contextSize: 1024, maxAgents: 1);
    when(broken.unload).thenThrow(StateError('stuck'));
    engineLoads([ModelEngineLoaded(model: broken)]);
    await host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );

    await expectLater(host.unload(), throwsStateError);
    final next = MockLoadedModel.serving(contextSize: 2048, maxAgents: 1);
    engineLoads([ModelEngineLoaded(model: next)]);

    expect(
      await host.load(
        ModelLoadRequest(identity: gemmaEntry.identity, maxAgents: 1),
      ),
      isA<ModelLoadSucceeded>(),
    );
    expect(host.hosted?.model, same(next));
  });

  test('unloads the previous model before loading the next', () async {
    final first = MockLoadedModel.serving(contextSize: 1024, maxAgents: 1);
    final second = MockLoadedModel.serving(contextSize: 2048, maxAgents: 1);
    engineLoads([ModelEngineLoaded(model: first)]);
    await host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );
    engineLoads([ModelEngineLoaded(model: second)]);

    await host.load(
      ModelLoadRequest(identity: gemmaEntry.identity, maxAgents: 1),
    );

    verifyInOrder([
      () => first.runtime.dispose(),
      first.unload,
      () => engine.load(any()),
    ]);
    expect(
      statuses,
      containsAllInOrder([isA<ModelUnloaded>(), isA<ModelFitting>()]),
    );
    expect(host.hosted?.entry, gemmaEntry);
  });

  test('runs loads and unloads in the order they were asked for', () async {
    final loading = StreamController<ModelEngineEvent>();
    final model = MockLoadedModel.serving(contextSize: 1024, maxAgents: 1);
    when(() => engine.load(any())).thenAnswer((_) => loading.stream);

    final load = host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );
    final unload = host.unload();
    await pumpEventQueue();
    verifyNever(model.unload);

    loading.add(ModelEngineLoaded(model: model));
    await load;
    await unload;

    verify(model.unload).called(1);
    expect(host.status, isA<ModelUnloaded>());
    await loading.close();
  });

  test('unloading with nothing loaded does nothing', () async {
    await host.unload();

    expect(statuses, isEmpty);
  });

  test('dispose during unload prevents a replacement load', () async {
    final model = MockLoadedModel.serving(contextSize: 8192, maxAgents: 1);
    final unloading = Completer<void>();
    when(model.unload).thenAnswer((_) => unloading.future);
    engineLoads([ModelEngineLoaded(model: model)]);
    await host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );
    final replacement = host.load(
      ModelLoadRequest(identity: gemmaEntry.identity, maxAgents: 1),
    );
    await untilCalled(model.unload);
    final closing = host.dispose();
    unloading.complete();
    expect(await replacement, isA<ModelLoadInterrupted>());
    await closing;
    verify(() => engine.load(any())).called(1);
    expect(host.hosted, isNull);
  });

  test('dispose abandons a load in flight', () async {
    var abandoned = false;
    final loading = StreamController<ModelEngineEvent>(
      onCancel: () => abandoned = true,
    );
    when(() => engine.load(any())).thenAnswer((_) => loading.stream);
    final load = host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );
    await pumpEventQueue();
    loading.add(const ModelEngineFitted(contextSize: 1024));
    await pumpEventQueue();

    await host.dispose();

    expect(abandoned, isTrue);
    expect(await load, isA<ModelLoadInterrupted>());
    expect(host.hosted, isNull);
    expect(host.status, isA<ModelUnloaded>());
  });

  test(
    'loads waiting behind dispose are interrupted without loading',
    () async {
      final disposed = host.dispose();
      final load = host.load(
        ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
      );
      await disposed;

      expect(await load, isA<ModelLoadInterrupted>());
      verifyNever(() => engine.load(any()));
    },
  );

  test('dispose unloads the model and ends status reports', () async {
    final model = MockLoadedModel.serving(contextSize: 1024, maxAgents: 1);
    engineLoads([ModelEngineLoaded(model: model)]);
    await host.load(
      ModelLoadRequest(identity: qwenEntry.identity, maxAgents: 1),
    );
    final done = host.statusChanges.toList();

    await host.dispose();

    verify(model.unload).called(1);
    expect(await done, [isA<ModelUnloaded>()]);
  });
}
