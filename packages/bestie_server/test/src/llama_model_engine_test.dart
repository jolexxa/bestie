import 'dart:async';
import 'dart:ffi';

import 'package:bestie_server/bestie_server.dart';
import 'package:engine_completions/engine_completions.dart';
import 'package:engine_llama/engine_llama.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:local_server/local_server.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

final class _MockPreparer extends Mock implements PromptPreparer {}

final class _MockLoader extends Mock implements LlamaModelLoader {}

final class _MockModel extends Mock implements LlamaModel {}

final class _MockContext extends Mock implements SnapshotContext {}

final class _MockSnapshot extends Mock implements LlamaSnapshot {}

final class _MockSequences extends Mock implements Sequences {}

final class _MockClient extends Mock implements LlamaClientApi {}

final class _MockLog extends Mock implements ServerLog {}

const _entry = ModelIndexEntry(
  localId: 'qwen',
  files: [IndexedFile(path: '/models/qwen.gguf', size: 1, modifiedMicros: 0)],
  displayName: 'Qwen',
  profileId: ModelProfileId.qwen3,
  architecture: 'qwen3',
  fileType: 'Q4_K_M',
  sizeBytes: 1,
  trainedContextLength: 32768,
  reasoning: ModelReasoningToggle(),
  defaultSampling: ModelSamplingDefaults(
    temperature: 0.6,
    topK: 20,
    topP: 0.95,
    minP: 0.05,
    penaltyRepeat: 1.1,
    penaltyLastN: 128,
  ),
  provenance: ModelScanned(root: '/models'),
  fingerprint: 'f',
);

BestFitMaxContextResult _fit({
  BestFitStatus status = BestFitStatus.success,
  int chosen = 16384,
  ProjectorMemory? projector,
  String errorMessage = 'not enough',
}) => BestFitMaxContextResult(
  status: status,
  chosenContextSize: chosen,
  projector: projector,
  devices: const [
    BestFitDeviceUsage(
      name: 'MTL0',
      usedBytes: 700,
      freeBytes: 900,
      totalBytes: 1000,
    ),
    BestFitDeviceUsage(
      name: 'CPU',
      usedBytes: 77,
      freeBytes: 5000,
      totalBytes: 8000,
    ),
  ],
  nIterations: 3,
  errorMessage: errorMessage,
);

ContextEnvelope _envelope({int perSequenceLimit = 16384}) => ContextEnvelope(
  contextSize: 16384,
  perSequenceLimit: perSequenceLimit,
  maxSequences: 3,
  maxBatchTokens: 512,
  microBatchTokens: 512,
  nSwa: 0,
);

void main() {
  late _MockLoader loader;
  late _MockModel model;
  late _MockContext context;
  late _MockSequences sequences;
  late _MockLog log;
  late int nativeCloses;
  late LlamaModelEngine engine;

  setUpAll(() {
    registerFallbackValue(
      const LlamaFitMaxContextRequest(
        path: '',
        contextOptions: LlamaContextOptions(
          contextSize: 1,
          nBatch: 1,
          nThreads: 1,
          nThreadsBatch: 1,
        ),
        minContextSize: 1,
        maxContextSize: 1,
        margins: FitMargins(gpuShare: 0, hostShare: 0),
      ),
    );
    registerFallbackValue(const LlamaModelLoadRequest(path: ''));
    registerFallbackValue(const SequenceRequest(sampling: EngineSampling()));
    registerFallbackValue(
      const LlamaCreateContextRequest(
        options: LlamaContextOptions(
          contextSize: 1,
          nBatch: 1,
          nThreads: 1,
          nThreadsBatch: 1,
        ),
      ),
    );
  });

  setUp(() {
    loader = _MockLoader();
    model = _MockModel();
    context = _MockContext();
    sequences = _MockSequences();
    log = _MockLog();
    nativeCloses = 0;
    engine = LlamaModelEngine(
      loader: loader,
      threads: 6,
      log: log,
      closeNative: () async => nativeCloses++,
    );
    when(
      () => loader.fitMaxContext(any()),
    ).thenAnswer((_) async => LlamaFitMaxContextSucceeded(_fit()));
    when(
      () => loader.load(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer((invocation) async {
      final onProgress =
          invocation.namedArguments[#onProgress] as void Function(double);
      onProgress(0.5);
      onProgress(1);
      return LlamaLoadModelSucceeded(model);
    });
    when(
      () => model.createContext(any()),
    ).thenAnswer((_) async => LlamaCreateContextSucceeded(context));
    when(model.dispose).thenAnswer((_) async => const ModelDisposed());
    when(
      () => model.tokenizer,
    ).thenReturn(
      LlamaTokenization(
        client: _MockClient(),
        model: LlamaModelHandle(pointer: nullptr, vocab: nullptr),
      ),
    );
    when(() => context.envelope).thenReturn(_envelope());
    when(() => context.sequences).thenReturn(sequences);
    when(
      context.dispose,
    ).thenAnswer((_) async => const DisposeContextSucceeded());
  });

  Future<List<ModelEngineEvent>> load({
    ModelIndexEntry entry = _entry,
    int? contextCap,
    String? projectorPath,
    KvCacheType kvCacheType = KvCacheType.q8_0,
  }) => engine
      .load(
        ModelEngineRequest(
          entry: entry,
          maxAgents: 3,
          contextCap: contextCap,
          projectorPath: projectorPath,
          kvCacheType: kvCacheType,
        ),
      )
      .toList();

  test('describes placement and only advertises an offered GPU argument', () {
    const bash = PromptTool(
      name: 'bash',
      description: '',
      parameters: {
        'properties': {
          'gpu': {
            'enum': ['exclusive'],
          },
        },
      },
    );
    final note = LocalPlacementNote(
      _fit(
        projector: const ProjectorMemory(
          options: ProjectorOptions(path: 'p', threads: 2),
          hostBytes: 1,
          gpuBytes: 0,
          shared: false,
        ),
      ),
    );
    expect(note.render([]), isNot(contains('exclusive')));
    final text = note.render([bash]);
    expect(text, contains('GPU MTL0'));
    expect(text, contains('vision projector runs on CPU'));
    expect(text, contains('"exclusive"'));
    const fit = BestFitMaxContextResult(
      status: BestFitStatus.success,
      chosenContextSize: 4000,
      nIterations: 1,
      devices: [
        BestFitDeviceUsage(
          name: 'CPU',
          usedBytes: 2147483648,
          freeBytes: 1,
          totalBytes: 8589934592,
        ),
      ],
    );
    final cpu = LocalPlacementNote(fit).render([bash]);
    expect(cpu, contains('2.00 GiB of 8.00 GiB total'));
    expect(cpu, isNot(contains('exclusive')));
  });

  group('residency', () {
    late LoadedModel loaded;
    late _MockSnapshot snapshot;

    setUp(() async {
      snapshot = _MockSnapshot();
      when(() => snapshot.bytes).thenReturn(123);
      when(() => context.save(maxBytes: 200)).thenReturn(snapshot);
      loaded = ((await load()).last as ModelEngineLoaded).model;
    });

    tearDown(() async {
      await loaded.runtime.dispose();
      await loaded.unload();
    });

    test(
      'reuses the fitted settings and frees the snapshot after restore',
      () async {
        expect(await loaded.restore(), isA<RestoreFailed>());
        expect(
          await loaded.suspend(maxBytes: 200),
          isA<ModelEvicted>().having((v) => v.bytes, 'bytes', 123),
        );
        expect(await loaded.suspend(maxBytes: 200), isA<ModelEvicted>());
        verifyInOrder([
          () => context.save(maxBytes: 200),
          context.dispose,
          model.dispose,
        ]);
        expect(
          await loaded.runtime.openPrimary('primary'),
          isA<AgentLeaseFailed>(),
        );
        when(() => context.restore(snapshot)).thenReturn(true);
        expect(await loaded.restore(), isA<ModelRestored>());
        verify(snapshot.dispose).called(1);
        final requests = verify(
          () => model.createContext(captureAny()),
        ).captured;
        expect(requests, hasLength(2));
        expect(requests.last, same(requests.first));
        verify(() => loader.fitMaxContext(any())).called(1);
      },
    );

    test('a refused save leaves the original resident intact', () async {
      when(
        () => context.save(maxBytes: 1),
      ).thenReturn(const LlamaSnapshotFailed('budget'));
      expect(await loaded.suspend(maxBytes: 1), isA<EvictionRefused>());
      verifyNever(context.dispose);
      verifyNever(model.dispose);
      expect(await loaded.suspend(maxBytes: 200), isA<ModelEvicted>());
    });

    test('a failed release never grants access to the device', () async {
      when(context.dispose).thenAnswer(
        (_) async =>
            const DisposeContextFailed(message: 'context', stackTrace: ''),
      );
      expect(await loaded.suspend(maxBytes: 200), isA<EvictionFailed>());
      verifyNever(model.dispose);
      verify(snapshot.dispose).called(1);
    });

    test('a failed weight release keeps inference closed', () async {
      when(model.dispose).thenAnswer(
        (_) async => const DisposeModelFailed(message: 'model', stackTrace: ''),
      );
      expect(await loaded.suspend(maxBytes: 200), isA<EvictionFailed>());
      expect(
        await loaded.runtime.openPrimary('primary'),
        isA<AgentLeaseFailed>(),
      );
      verify(snapshot.dispose).called(1);
    });

    test(
      'a failed setup can be retried and a bad restore frees the new context',
      () async {
        await loaded.suspend(maxBytes: 200);
        when(() => model.createContext(any())).thenAnswer(
          (_) async =>
              const LlamaCreateContextFailed(message: 'memory', stackTrace: ''),
        );
        expect(await loaded.restore(), isA<RestoreFailed>());
        when(
          () => model.createContext(any()),
        ).thenAnswer((_) async => LlamaCreateContextSucceeded(context));
        when(() => context.restore(snapshot)).thenReturn(false);
        expect(await loaded.restore(), isA<RestoreFailed>());
        verify(context.dispose).called(2);
        verifyNever(snapshot.dispose);
        when(() => context.restore(snapshot)).thenReturn(true);
        expect(await loaded.restore(), isA<ModelRestored>());
        verify(snapshot.dispose).called(1);
      },
    );
  });

  test('loads the placement selected by fitting the requested pair', () async {
    const projector = ProjectorMemory(
      options: ProjectorOptions(path: 'vision', threads: 6),
      gpuBytes: 0,
      hostBytes: 300,
      shared: false,
    );
    when(() => loader.fitMaxContext(any())).thenAnswer(
      (_) async => LlamaFitMaxContextSucceeded(_fit(projector: projector)),
    );
    when(() => model.createContext(any())).thenAnswer(
      (_) async =>
          LlamaCreateContextSucceeded(context, preparer: _MockPreparer()),
    );
    final events = await load(
      entry: _entry.copyWith(profileId: ModelProfileId.museGlimmer),
      projectorPath: 'vision',
    );
    expect(
      (events.last as ModelEngineLoaded).model.placement,
      ProjectorPlacement.cpu,
    );
    final request =
        verify(() => loader.fitMaxContext(captureAny())).captured.single
            as LlamaFitMaxContextRequest;
    expect(request.projectorPath, 'vision');
    final actual =
        verify(() => model.createContext(captureAny())).captured.single
            as LlamaCreateContextRequest;
    expect(actual.projector, same(projector.options));
  });

  test('refuses to expose image embeddings through diagnostics', () async {
    engine = LlamaModelEngine(
      loader: loader,
      threads: 6,
      log: log,
      closeNative: () async {},
      dumpsEmbeddings: true,
    );
    final events = await load(
      entry: _entry.copyWith(profileId: ModelProfileId.qwen4exp),
      projectorPath: 'vision',
    );
    expect(
      (events.single as ModelEngineFailed).reason,
      contains('MTMD_DEBUG_EMBEDDINGS'),
    );
    verifyNever(() => loader.fitMaxContext(any()));
  });

  test('refuses a projector for a text formatter before fitting', () async {
    final events = await load(projectorPath: 'vision');
    expect(events.single, isA<ModelEngineFailed>());
    verifyNever(() => loader.fitMaxContext(any()));
  });

  test('cleans up when the requested encoder is absent', () async {
    final events = await load(
      entry: _entry.copyWith(profileId: ModelProfileId.qwen4exp),
      projectorPath: 'vision',
    );
    expect(events.last, isA<ModelEngineFailed>());
    verify(context.dispose).called(1);
    verify(model.dispose).called(1);
  });

  test('fits and runs the KV cache in the type asked for', () async {
    for (final MapEntry(key: asked, value: runs) in {
      KvCacheType.f16: LlamaKvCacheType.f16,
      KvCacheType.q8_0: LlamaKvCacheType.q8_0,
      KvCacheType.q4_0: LlamaKvCacheType.q4_0,
    }.entries) {
      clearInteractions(loader);
      await load(kvCacheType: asked);
      final fit =
          verify(() => loader.fitMaxContext(captureAny())).captured.single
              as LlamaFitMaxContextRequest;
      expect(fit.contextOptions.kvCacheType, runs);
    }
  });

  String failureOf(List<ModelEngineEvent> events) =>
      (events.last as ModelEngineFailed).reason;

  test('is never lost from inside its own isolate', () {
    expect(engine.lost, doesNotComplete);
  });

  test('fits, loads, and serves a model', () async {
    final events = await load(contextCap: 20000);

    expect(events, [
      isA<ModelEngineFitted>().having(
        (fitted) => fitted.contextSize,
        'context',
        16384,
      ),
      isA<ModelEngineProgressed>().having(
        (progressed) => progressed.progress,
        'progress',
        0.5,
      ),
      isA<ModelEngineProgressed>(),
      isA<ModelEngineLoaded>(),
    ]);
    final loaded = (events.last as ModelEngineLoaded).model;
    expect(loaded.deviceBytes, 777);
    expect(loaded.runtime, isA<ScheduledEngineCompletionRuntime>());
    expect(loaded.runtime.contextSize, 16384);
    expect(loaded.runtime.maxAgents, 3);

    final fit =
        verify(() => loader.fitMaxContext(captureAny())).captured.single
            as LlamaFitMaxContextRequest;
    expect(fit.path, '/models/qwen.gguf');
    expect(fit.maxContextSize, 20000);
    expect(fit.minContextSize, 2048);
    expect(fit.margins.gpuShare, 0.10);
    expect(fit.margins.hostShare, 0.15);
    verifyNever(loader.getDeviceInfo);
    final options = fit.contextOptions;
    expect(options.contextSize, 20000);
    expect(options.nBatch, 512);
    expect(options.nThreads, 6);
    expect(options.nThreadsBatch, 6);
    expect(options.useFlashAttn, isTrue);
    expect(options.maxSequences, 3);
    expect(options.useUnifiedKvCache, isTrue);
    expect(options.kvCacheType, LlamaKvCacheType.q8_0);
    expect(options.contextCheckpointCount, 4);

    final created =
        verify(() => model.createContext(captureAny())).captured.single
            as LlamaCreateContextRequest;
    expect(created.options, options.copyWith(contextSize: 16384));
    verify(
      () => log.info(
        'Fitted qwen at 16384 tokens: '
        'MTL0 uses 700 of 900 free, 1000 total; '
        'CPU uses 77 of 5000 free, 8000 total.',
      ),
    ).called(1);
  });

  test("serves the model's sampling defaults", () async {
    when(() => sequences.acquire(any())).thenReturn(
      const RequestSequenceFailed(message: 'full', stackTrace: ''),
    );
    final events = await load();
    final runtime = (events.last as ModelEngineLoaded).model.runtime;

    await runtime.openPrimary('main');

    final request =
        verify(() => sequences.acquire(captureAny())).captured.single
            as SequenceRequest;
    expect(
      request.sampling,
      const EngineSampling(
        temperature: 0.6,
        topK: 20,
        topP: 0.95,
        minP: 0.05,
        penaltyRepeat: 1.1,
        penaltyLastN: 128,
      ),
    );
    await runtime.dispose();
  });

  test('fits up to the trained length without a cap', () async {
    await load();

    final fit =
        verify(() => loader.fitMaxContext(captureAny())).captured.single
            as LlamaFitMaxContextRequest;
    expect(fit.maxContextSize, 32768);
  });

  test('never fits past the trained length or below a small one', () async {
    await load(
      entry: _entry.copyWith(trainedContextLength: 1024),
      contextCap: 4096,
    );

    final fit =
        verify(() => loader.fitMaxContext(captureAny())).captured.single
            as LlamaFitMaxContextRequest;
    expect(fit.maxContextSize, 1024);
    expect(fit.minContextSize, 1024);
  });

  test('unloading frees the context, then the model', () async {
    final loaded = ((await load()).last as ModelEngineLoaded).model;

    await loaded.unload();

    verifyInOrder([context.dispose, model.dispose]);
  });

  test(
    'reports prediction errors separately from insufficient memory',
    () async {
      when(() => loader.fitMaxContext(any())).thenAnswer(
        (_) async => LlamaFitMaxContextSucceeded(
          _fit(status: BestFitStatus.error, errorMessage: 'no devices'),
        ),
      );

      expect(failureOf(await load()), 'no devices');
      verifyNever(
        () => loader.load(any(), onProgress: any(named: 'onProgress')),
      );
    },
  );

  void failFit(List<BestFitDeviceUsage> devices) {
    when(() => loader.fitMaxContext(any())).thenAnswer(
      (_) async => LlamaFitMaxContextSucceeded(
        BestFitMaxContextResult(
          status: BestFitStatus.failure,
          chosenContextSize: 0,
          devices: devices,
          nIterations: 1,
          errorMessage: 'not enough',
        ),
      ),
    );
  }

  const host = BestFitDeviceUsage(
    name: 'Host',
    usedBytes: 1 << 30,
    freeBytes: 24 << 30,
    totalBytes: 32 << 30,
  );

  test(
    'reports free VRAM per GPU at the failed fit, excluding host RAM',
    () async {
      failFit(const [
        BestFitDeviceUsage(
          name: 'CUDA0',
          usedBytes: 14 << 30,
          freeBytes: 25 << 29,
          totalBytes: 16 << 30,
        ),
        BestFitDeviceUsage(
          name: 'CUDA1',
          usedBytes: 4 << 30,
          freeBytes: 0,
          totalBytes: 8 << 30,
        ),
        host,
      ]);

      expect(
        failureOf(await load()),
        'Model does not fit (free VRAM 12.50 GiB on CUDA0, 0.00 GiB on CUDA1) '
        'at 2048 tokens with reserved headroom.',
      );
      verifyNever(
        () => loader.load(any(), onProgress: any(named: 'onProgress')),
      );
    },
  );

  test(
    'keeps the effective minimum and omits VRAM on CPU-only systems',
    () async {
      failFit(const [host]);
      expect(
        failureOf(await load(contextCap: 1024)),
        'Model does not fit at 1024 tokens with reserved headroom.',
      );
    },
  );

  test('does not present an unknown GPU budget as zero free VRAM', () async {
    failFit(const [
      BestFitDeviceUsage(
        name: 'GPU',
        usedBytes: 1,
        freeBytes: 0,
        totalBytes: 0,
      ),
      host,
    ]);
    expect(failureOf(await load()), isNot(contains('VRAM')));
  });

  test('fails when fitting fails', () async {
    when(() => loader.fitMaxContext(any())).thenAnswer(
      (_) async =>
          const LlamaFitMaxContextFailed(message: 'bad file', stackTrace: ''),
    );

    expect(failureOf(await load()), 'bad file');
  });

  test('fails when the weights do not load', () async {
    when(
      () => loader.load(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer(
      (_) async =>
          const LlamaLoadModelFailed(message: 'corrupt', stackTrace: ''),
    );

    expect(failureOf(await load()), 'corrupt');
  });

  test('frees the model when its context cannot be made', () async {
    when(() => model.createContext(any())).thenAnswer(
      (_) async =>
          const LlamaCreateContextFailed(message: 'no memory', stackTrace: ''),
    );

    expect(failureOf(await load()), 'no memory');
    verify(model.dispose).called(1);
  });

  test('refuses a context whose KV cache is not unified', () async {
    when(
      () => context.envelope,
    ).thenReturn(_envelope(perSequenceLimit: 5461));

    expect(failureOf(await load()), contains('not unified'));
    verifyInOrder([context.dispose, model.dispose]);
  });

  test('reports a load that breaks as a failure', () async {
    when(() => loader.fitMaxContext(any())).thenThrow(StateError('ffi gone'));

    expect(failureOf(await load()), contains('ffi gone'));
  });

  test('does not start loading until listened to', () async {
    engine.load(
      const ModelEngineRequest(
        entry: _entry,
        maxAgents: 3,
        kvCacheType: KvCacheType.q8_0,
      ),
    );
    await pumpEventQueue();

    verifyNever(() => loader.fitMaxContext(any()));
  });

  test('a load abandoned once fitted never reads the weights', () async {
    late final StreamSubscription<ModelEngineEvent> subscription;
    subscription = engine
        .load(
          const ModelEngineRequest(
            entry: _entry,
            maxAgents: 3,
            kvCacheType: KvCacheType.q8_0,
          ),
        )
        .listen((event) {
          if (event is ModelEngineFitted) unawaited(subscription.cancel());
        });
    await pumpEventQueue();

    verifyNever(() => loader.load(any(), onProgress: any(named: 'onProgress')));
  });

  test('weights read after the load was abandoned are freed', () async {
    late final StreamSubscription<ModelEngineEvent> subscription;
    subscription = engine
        .load(
          const ModelEngineRequest(
            entry: _entry,
            maxAgents: 3,
            kvCacheType: KvCacheType.q8_0,
          ),
        )
        .listen((event) {
          if (event is ModelEngineProgressed) unawaited(subscription.cancel());
        });
    await pumpEventQueue();

    verify(model.dispose).called(1);
    verifyNever(() => model.createContext(any()));
  });

  test('a model built after its load was abandoned is unloaded', () async {
    final creating = Completer<LlamaCreateContextResult>();
    when(() => model.createContext(any())).thenAnswer((_) => creating.future);
    final subscription = engine
        .load(
          const ModelEngineRequest(
            entry: _entry,
            maxAgents: 3,
            kvCacheType: KvCacheType.q8_0,
          ),
        )
        .listen((_) {});
    await pumpEventQueue();

    await subscription.cancel();
    creating.complete(LlamaCreateContextSucceeded(context));
    await pumpEventQueue();

    verifyInOrder([context.dispose, model.dispose]);
  });

  test('close waits for a load in flight before freeing natives', () async {
    when(
      loader.close,
    ).thenAnswer((_) async => const LlamaModelLoaderClosed());
    final reading = Completer<LlamaLoadModelResult>();
    when(
      () => loader.load(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) => reading.future);
    final subscription = engine
        .load(
          const ModelEngineRequest(
            entry: _entry,
            maxAgents: 3,
            kvCacheType: KvCacheType.q8_0,
          ),
        )
        .listen((_) {});
    await pumpEventQueue();
    await subscription.cancel();

    final closed = engine.close();
    await pumpEventQueue();
    verifyNever(loader.close);

    reading.complete(LlamaLoadModelSucceeded(model));
    await closed;

    verifyInOrder([model.dispose, loader.close]);
    expect(nativeCloses, 1);
    verifyNever(() => model.createContext(any()));
  });

  test('closes the loader, then the native libraries', () async {
    when(
      loader.close,
    ).thenAnswer((_) async => const LlamaModelLoaderClosed());

    await engine.close();

    verify(loader.close).called(1);
    expect(nativeCloses, 1);
  });

  test('reports models left loaded at shutdown', () async {
    when(
      loader.close,
    ).thenAnswer(
      (_) async => const LlamaModelLoaderCloseRefused(liveModels: 2),
    );

    await engine.close();

    verify(
      () => log.error('2 models were still loaded at shutdown.'),
    ).called(1);
    expect(nativeCloses, 1);
  });
}
