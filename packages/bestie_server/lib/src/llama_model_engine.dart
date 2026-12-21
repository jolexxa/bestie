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

String _gib(int bytes) => '${(bytes / (1 << 30)).toStringAsFixed(2)} GiB';

/// Static estimates for the chosen context, including any projector.
/// Mapped host pages and shared device allocations may overlap.
@model
final class LocalPlacementNote {
  LocalPlacementNote(BestFitMaxContextResult fit)
    : _devices = fit.devices,
      _projector = fit.projector?.options;

  final List<BestFitDeviceUsage> _devices;
  final ProjectorOptions? _projector;

  String render(List<PromptTool> tools) {
    final gpus = _devices
        .take(_devices.length - 1)
        .where((d) => d.usedBytes > 0);
    final host = _devices.last;
    final memory = [
      for (final gpu in gpus) _estimate(gpu, 'GPU ${gpu.name}'),
      _estimate(host, 'host RAM (including mapped files)'),
    ];
    final placement = gpus.isEmpty ? 'on CPU' : 'with GPU acceleration';
    final text = StringBuffer(
      'Bestie is running you locally $placement. Estimated memory at load '
      'is ${memory.join(', ')}. These figures can overlap.',
    );
    if (_projector case final projector?) {
      text.write(
        ' The vision projector runs on ${projector.gpuDevice ?? 'CPU'}.',
      );
    }
    if (gpus.isNotEmpty && tools.any(_offersExclusiveGpu)) {
      text.write(
        ' For a short command that needs the GPU exclusively, call bash '
        'with gpu set to "exclusive". Bestie pauses all local inference, '
        'unloads the model, then restores it after the commands exit.',
      );
    }
    return text.toString();
  }

  static String _estimate(BestFitDeviceUsage device, String label) {
    final capacity = device.totalBytes > 0
        ? ' of ${_gib(device.totalBytes)} total'
        : '';
    return '${_gib(device.usedBytes)}$capacity on $label';
  }

  static bool _offersExclusiveGpu(PromptTool tool) => switch (tool) {
    PromptTool(
      name: 'bash',
      parameters: {'properties': {'gpu': {'enum': final List<Object?> modes}}},
    ) =>
      modes.contains('exclusive'),
    _ => false,
  };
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
    final minimum = math.min(LlamaServerDefaults.minimumContext, cap);
    final BestFitMaxContextResult fit;
    switch (await _loader.fitMaxContext(
      LlamaFitMaxContextRequest(
        path: entry.path,
        contextOptions: options,
        minContextSize: minimum,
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
        _log.info('Could not fit ${entry.localId}: ${result.errorMessage}');
        return emit(ModelEngineFailed(reason: _fitFailure(result, minimum)));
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

    final projector = fit.projector?.options;
    final configuration = _ModelConfiguration(
      _loader,
      LlamaModelLoadRequest(path: entry.path),
      LlamaCreateContextRequest(
        options: options.copyWith(contextSize: fit.chosenContextSize),
        projector: projector,
      ),
      vision: request.projectorPath != null,
    );
    final _Resident resident;
    switch (await configuration.open(
      onProgress: (progress) => emit(ModelEngineProgressed(progress: progress)),
      wanted: wanted,
    )) {
      case _OpenFailed(:final message):
        return emit(ModelEngineFailed(reason: message));
      case final _Resident opened:
        resident = opened;
    }
    final context = resident.context;
    final allocator = LeaseAllocator(context: context);
    final defaults = entry.defaultSampling;
    final scheduler = BatchingSequenceScheduler(
      sequences: context.sequences,
      allocator: allocator,
      contextCheckpointCount: LlamaServerDefaults.contextCheckpoints,
    );
    final loaded = _LlamaLoadedModel(
      configuration: configuration,
      resident: resident,
      allocator: allocator,
      scheduler: scheduler,
      runtime: ScheduledEngineCompletionRuntime(
        preparer: resident.preparer,
        allocator: allocator,
        scheduler: scheduler,
        tokenizer: resident.model.tokenizer,
        profile: profile,
        systemNote: LocalPlacementNote(fit).render,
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
    );
    if (wanted()) return emit(ModelEngineLoaded(model: loaded));
    await loaded.runtime.dispose();
    await loaded.unload();
  }

  static String _fitFailure(BestFitMaxContextResult result, int minimum) {
    final devices = result.devices;
    final free = [
      for (var i = 0; i < devices.length - 1; i++)
        if (devices[i].totalBytes > 0 || devices[i].freeBytes > 0)
          '${_gib(devices[i].freeBytes)} on ${devices[i].name}',
    ];
    final vram = free.isEmpty ? '' : ' (free VRAM ${free.join(', ')})';
    return 'Model does not fit$vram at $minimum tokens with reserved headroom.';
  }

  static String _describe(BestFitDeviceUsage device) =>
      '${device.name} uses ${device.usedBytes} of ${device.freeBytes} free, '
      '${device.totalBytes} total';
}

@model
final class _ModelConfiguration {
  const _ModelConfiguration(
    this.loader,
    this.weights,
    this.request, {
    required this.vision,
  });
  final LlamaModelLoader loader;
  final LlamaModelLoadRequest weights;
  final LlamaCreateContextRequest request;
  final bool vision;

  Future<_OpenResult> open({
    required void Function(double) onProgress,
    bool Function()? wanted,
  }) async {
    final LlamaModel model;
    switch (await loader.load(weights, onProgress: onProgress)) {
      case LlamaLoadModelSucceeded(model: final loaded):
        model = loaded;
      case LlamaLoadModelFailed(:final message):
        return _OpenFailed(message);
    }
    if (wanted?.call() == false) {
      await model.dispose();
      return const _OpenFailed('Load cancelled.');
    }
    switch (await model.createContext(request)) {
      case LlamaCreateContextFailed(:final message):
        await model.dispose();
        return _OpenFailed(message);
      case LlamaCreateContextSucceeded(:final context, :final preparer):
        final resident = _Resident(model, context, preparer);
        if (vision && (preparer == null || request.projector == null)) {
          await resident.release();
          return const _OpenFailed('The vision encoder did not open.');
        }
        final envelope = context.envelope;
        if (envelope.perSequenceLimit < envelope.contextSize) {
          await resident.release();
          return _OpenFailed(
            'The KV cache is not unified: each sequence holds '
            '${envelope.perSequenceLimit} of ${envelope.contextSize} tokens.',
          );
        }
        return resident;
    }
  }
}

@model
sealed class _OpenResult {
  const _OpenResult();
}

@model
final class _OpenFailed extends _OpenResult {
  const _OpenFailed(this.message);
  final String message;
}

@model
sealed class _Resources {
  Future<void> dispose();
}

@model
final class _Resident extends _OpenResult implements _Resources {
  const _Resident(this.model, this.context, this.preparer);
  final LlamaModel model;
  final SnapshotContext context;
  final PromptPreparer? preparer;

  Future<String?> release() async {
    if (await context.dispose() case DisposeContextFailed(:final message)) {
      return message;
    }
    if (await model.dispose() case DisposeModelFailed(:final message)) {
      return message;
    }
    return null;
  }

  @override
  Future<void> dispose() async {
    await release();
  }
}

@model
final class _Suspended implements _Resources {
  const _Suspended(this.snapshot);
  final LlamaSnapshot snapshot;

  @override
  Future<void> dispose() async => snapshot.dispose();
}

@dataSource
final class _LlamaLoadedModel implements LoadedModel {
  _LlamaLoadedModel({
    required this.runtime,
    required this.deviceBytes,
    required this.placement,
    required _ModelConfiguration configuration,
    required LeaseAllocator allocator,
    required BatchingSequenceScheduler scheduler,
    required _Resident resident,
  }) : _configuration = configuration,
       _allocator = allocator,
       _scheduler = scheduler,
       _resources = resident;

  @override
  final ScheduledEngineCompletionRuntime runtime;

  @override
  final int deviceBytes;

  @override
  final ProjectorPlacement? placement;

  final _ModelConfiguration _configuration;
  final LeaseAllocator _allocator;
  final BatchingSequenceScheduler _scheduler;
  _Resources _resources;

  @override
  Future<ModelSuspension> suspend({required int maxBytes}) async {
    final resident = _resources;
    if (resident is _Suspended) return ModelEvicted(resident.snapshot.bytes);
    resident as _Resident;
    await runtime.pause();
    switch (resident.context.save(maxBytes: maxBytes)) {
      case LlamaSnapshotFailed(:final message):
        _resume(resident);
        return EvictionRefused(message);
      case final LlamaSnapshot snapshot:
        if (await resident.release() case final error?) {
          snapshot.dispose();
          return EvictionFailed(error);
        }
        _resources = _Suspended(snapshot);
        return ModelEvicted(snapshot.bytes);
    }
  }

  @override
  Future<ModelRestoration> restore() async {
    final resources = _resources;
    if (resources is _Resident) {
      return const RestoreFailed('The model is not suspended.');
    }
    final snapshot = (resources as _Suspended).snapshot;
    switch (await _configuration.open(onProgress: (_) {})) {
      case _OpenFailed(:final message):
        return RestoreFailed(message);
      case final _Resident resident:
        final context = resident.context;
        if (!context.restore(snapshot) || !_allocator.rebind(context)) {
          await resident.dispose();
          return const RestoreFailed(
            'The saved context could not be restored.',
          );
        }
        _scheduler.rebind(context.sequences);
        _resources = resident;
        snapshot.dispose();
        _resume(resident);
        return const ModelRestored();
    }
  }

  void _resume(_Resident resident) => runtime.resume(
    tokenizer: resident.model.tokenizer,
    preparer: resident.preparer,
  );

  @override
  Future<void> unload() => _resources.dispose();
}

extension on KvCacheType {
  LlamaKvCacheType get llama => switch (this) {
    KvCacheType.f16 => LlamaKvCacheType.f16,
    KvCacheType.q8_0 => LlamaKvCacheType.q8_0,
    KvCacheType.q4_0 => LlamaKvCacheType.q4_0,
  };
}
