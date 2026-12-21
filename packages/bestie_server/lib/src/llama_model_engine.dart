import 'dart:async';
import 'dart:math' as math;

import 'package:engine_completions/engine_completions.dart';
import 'package:engine_llama/engine_llama.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_scheduler/engine_scheduler.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server/local_server.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:server_lifecycle/server_lifecycle.dart';

/// The context settings every model loads with: flash attention, a KV cache
/// shared by every sequence in the type the request asks for, and a ring of
/// checkpoints for models whose reused prefixes need restoring.
@model
abstract final class LlamaServerDefaults {
  static const batchTokens = 512;
  static const contextCheckpoints = 4;

  /// The smallest context worth loading a model with.
  static const minimumContext = 2048;

  /// Preserve 10% of each selected GPU and 15% of host RAM.
  static const fitMargins = FitMargins(gpuShare: 0.10, hostShare: 0.15);
}

/// Loads models with llama.cpp and serves them through the completion
/// runtime.
@dataSource
final class LlamaModelEngine implements ModelEngine {
  LlamaModelEngine({
    required LlamaModelLoader loader,
    required int threads,
    required ServerLog log,
    required Future<void> Function() closeNative,
    bool dumpsEmbeddings = false,
  }) : _loader = loader,
       _threads = threads,
       _dumpsEmbeddings = dumpsEmbeddings,
       _log = log,
       _closeNative = closeNative;

  final LlamaModelLoader _loader;
  final int _threads;
  final bool _dumpsEmbeddings;
  final ServerLog _log;
  final Future<void> Function() _closeNative;
  final _loads = <Future<void>>{};

  /// Runs in the engine's own isolate, so losing it takes the isolate down
  /// instead of ever completing this.
  @override
  Future<String> get lost => Completer<String>().future;

  /// Loads once listened to. A listener that leaves stops the load at the
  /// next stage, freeing whatever it already holds.
  @override
  Stream<ModelEngineEvent> load(ModelEngineRequest request) {
    late final StreamController<ModelEngineEvent> events;
    events = StreamController<ModelEngineEvent>(
      sync: true,
      onListen: () {
        late final Future<void> loading;
        loading = _load(request, events.add, wanted: () => events.hasListener)
            .catchError(
              (Object error) => events.add(ModelEngineFailed(reason: '$error')),
            )
            .whenComplete(() {
              _loads.remove(loading);
              return events.close();
            });
        _loads.add(loading);
      },
    );
    return events.stream;
  }

  /// Waits for loads still running to wind down, then frees the loader and
  /// the native libraries they use.
  @override
  Future<void> close() async {
    await Future.wait([..._loads]);
    switch (await _loader.close()) {
      case LlamaModelLoaderClosed():
        break;
      case LlamaModelLoaderCloseRefused(:final liveModels):
        _log.error('$liveModels models were still loaded at shutdown.');
    }
    await _closeNative();
  }

  Future<void> _load(
    ModelEngineRequest request,
    void Function(ModelEngineEvent event) emit, {
    required bool Function() wanted,
  }) async {
    final entry = request.entry;
    if (request.projectorPath != null && _dumpsEmbeddings) {
      return emit(
        const ModelEngineFailed(
          reason: 'Unset MTMD_DEBUG_EMBEDDINGS to use images privately.',
        ),
      );
    }
    final profile = ModelProfiles.profileFor(entry.profileId);

    if (request.projectorPath != null &&
        profile.formatter is! ImagePromptFormatter) {
      return emit(
        const ModelEngineFailed(
          reason: 'This prompt profile does not support images.',
        ),
      );
    }
    final trained = entry.trainedContextLength;
    final cap = math.min(request.contextCap ?? trained, trained);
    final options = LlamaContextOptions(
      contextSize: cap,
      nBatch: LlamaServerDefaults.batchTokens,
      nThreads: _threads,
      nThreadsBatch: _threads,
      useFlashAttn: true,
      maxSequences: request.maxAgents,
      useUnifiedKvCache: true,
      kvCacheType: request.kvCacheType.llama,
      contextCheckpointCount: LlamaServerDefaults.contextCheckpoints,
    );
    final BestFitMaxContextResult fit;
    switch (await _loader.fitMaxContext(
      LlamaFitMaxContextRequest(
        path: entry.path,
        contextOptions: options,
        minContextSize: math.min(LlamaServerDefaults.minimumContext, cap),
        maxContextSize: cap,
        margins: LlamaServerDefaults.fitMargins,
        projectorPath: request.projectorPath,
      ),
    )) {
      case LlamaFitMaxContextSucceeded(:final result) when result.fits:
        fit = result;
      case LlamaFitMaxContextSucceeded(:final result)
          when result.status == BestFitStatus.error:
        return emit(ModelEngineFailed(reason: result.errorMessage));
      case LlamaFitMaxContextSucceeded(:final result):
        return emit(
          ModelEngineFailed(
            reason: 'The model does not fit in memory. ${result.errorMessage}',
          ),
        );
      case LlamaFitMaxContextFailed(:final message):
        return emit(ModelEngineFailed(reason: message));
    }
    _log.info(
      'Fitted ${entry.localId} at ${fit.chosenContextSize} tokens: '
      '${fit.devices.map(_describe).join('; ')}.',
    );
    if (fit.projector case final projector?) {
      _log.info(
        'Projector on ${projector.options.gpuDevice ?? 'CPU'} '
        'uses ${projector.gpuBytes} GPU bytes and '
        '${projector.hostBytes} host bytes.',
      );
    }
    emit(ModelEngineFitted(contextSize: fit.chosenContextSize));
    if (!wanted()) return;

    final LlamaModel model;
    switch (await _loader.load(
      LlamaModelLoadRequest(path: entry.path),
      onProgress: (progress) => emit(ModelEngineProgressed(progress: progress)),
    )) {
      case LlamaLoadModelSucceeded(model: final loaded):
        model = loaded;
      case LlamaLoadModelFailed(:final message):
        return emit(ModelEngineFailed(reason: message));
    }
    if (!wanted()) {
      await model.dispose();
      return;
    }

    final Context context;
    final PromptPreparer? preparer;
    switch (await model.createContext(
      LlamaCreateContextRequest(
        options: options.copyWith(contextSize: fit.chosenContextSize),
        projector: fit.projector?.options,
      ),
    )) {
      case LlamaCreateContextSucceeded(
        context: final created,
        preparer: final input,
      ):
        preparer = input;
        context = created;
      case LlamaCreateContextFailed(:final message):
        await model.dispose();
        return emit(ModelEngineFailed(reason: message));
    }

    final projector = fit.projector?.options;
    if (request.projectorPath != null &&
        (preparer == null || projector == null)) {
      await context.dispose();
      await model.dispose();
      return emit(
        const ModelEngineFailed(reason: 'The vision encoder did not open.'),
      );
    }
    final envelope = context.envelope;
    if (envelope.perSequenceLimit < envelope.contextSize) {
      await context.dispose();
      await model.dispose();
      return emit(
        ModelEngineFailed(
          reason:
              'The KV cache is not unified: each sequence holds '
              '${envelope.perSequenceLimit} of ${envelope.contextSize} '
              'tokens.',
        ),
      );
    }

    final allocator = LeaseAllocator(context: context);
    final defaults = entry.defaultSampling;
    final loaded = _LlamaLoadedModel(
      runtime: ScheduledEngineCompletionRuntime(
        preparer: preparer,
        allocator: allocator,
        scheduler: BatchingSequenceScheduler(
          sequences: context.sequences,
          allocator: allocator,
          contextCheckpointCount: LlamaServerDefaults.contextCheckpoints,
        ),
        tokenizer: model.tokenizer,
        profile: profile,
        defaultSampling: EngineSampling(
          temperature: defaults.temperature,
          topK: defaults.topK,
          topP: defaults.topP,
          minP: defaults.minP,
          penaltyRepeat: defaults.penaltyRepeat,
          penaltyLastN: defaults.penaltyLastN,
        ),
      ),
      deviceBytes: fit.usedBytes,
      placement: switch (projector) {
        null => null,
        ProjectorOptions(gpuDevice: null) => ProjectorPlacement.cpu,
        _ => ProjectorPlacement.gpu,
      },
      context: context,
      model: model,
    );
    if (wanted()) return emit(ModelEngineLoaded(model: loaded));
    await loaded.runtime.dispose();
    await loaded.unload();
  }

  static String _describe(BestFitDeviceUsage device) =>
      '${device.name} uses ${device.usedBytes} of ${device.freeBytes} free, '
      '${device.totalBytes} total';
}

@dataSource
final class _LlamaLoadedModel implements LoadedModel {
  _LlamaLoadedModel({
    required this.runtime,
    required this.deviceBytes,
    required this.placement,
    required Context context,
    required LlamaModel model,
  }) : _context = context,
       _model = model;

  @override
  final EngineCompletionRuntime runtime;

  @override
  final int deviceBytes;

  @override
  final ProjectorPlacement? placement;

  final Context _context;
  final LlamaModel _model;

  @override
  Future<void> unload() async {
    await _context.dispose();
    await _model.dispose();
  }
}

extension on KvCacheType {
  LlamaKvCacheType get llama => switch (this) {
    KvCacheType.f16 => LlamaKvCacheType.f16,
    KvCacheType.q8_0 => LlamaKvCacheType.q8_0,
    KvCacheType.q4_0 => LlamaKvCacheType.q4_0,
  };
}
