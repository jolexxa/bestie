// Native llama bindings use generated C names.
// ignore_for_file: non_constant_identifier_names

import 'dart:convert';
import 'dart:ffi';

import 'package:engine_llama/src/native/native.dart';
import 'package:ffi/ffi.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';
import 'package:test/test.dart';

import '../../fixtures/fake_bindings.dart';
import '../../fixtures/fake_llama_cpp_bindings_stubs.dart';
import '../../fixtures/fake_mtmd_bindings.dart';

void main() {
  group('BestFitClient', () {
    const request = LlamaFitMaxContextRequest(
      path: '/models/qwen.gguf',
      contextOptions: LlamaContextOptions(
        contextSize: 32768,
        nBatch: 512,
        nThreads: 4,
        nThreadsBatch: 4,
        maxSequences: 2,
      ),
      minContextSize: 2048,
      maxContextSize: 32768,
      margins: FitMargins(gpuShare: 0.1, hostShare: 0.15),
    );

    BestFitMaxContextResult predict(_FakeBestFitBindings common) =>
        BestFitClient(
          llamaBindings: FakeLlamaCppBindings(),
          commonBindings: common,
        ).fitMaxContext(request);

    group('projector memory', () {
      late FakeMtmdBindings llama;
      late _FakeBestFitBindings common;
      setUp(() {
        llama = FakeMtmdBindings();
        common = _FakeBestFitBindings()
          ..discovery = _prediction(
            nDevices: 1,
            devices: const [
              _DeviceMemory(name: 'GPU0', total: 1000, used: 300),
              _DeviceMemory(name: 'Host', total: 8000, used: 900),
            ],
          );
      });
      BestFitMaxContextResult fit() =>
          BestFitClient(
            llamaBindings: llama,
            commonBindings: common,
          ).fitMaxContext(
            const LlamaFitMaxContextRequest(
              path: 'model',
              projectorPath: 'vision',
              contextOptions: LlamaContextOptions(
                contextSize: 8192,
                nBatch: 512,
                nThreads: 6,
                nThreadsBatch: 6,
              ),
              minContextSize: 2048,
              maxContextSize: 8192,
              margins: FitMargins(gpuShare: 0.1, hostShare: 0.15),
            ),
          );

      test('reserves GPU and CPU scratch in addition to safety margins', () {
        final result = fit();
        expect(result.fits, isTrue);
        expect(result.projector!.options.gpuDevice, 'GPU0');
        expect(result.devices.map((d) => d.projectorBytes), [350, 20]);
        expect(result.usedBytes, 1570);
        expect(common.lastHeadroom.take(2), [450, 1220]);
        expect(llama.placements, [1]);
      });
      test('shared GPU bytes constrain both pools and count once', () {
        for (final integrated in [false, true]) {
          llama
            ..integrated = integrated
            ..shared = !integrated;
          expect(fit().usedBytes, 1570);
          expect(common.lastHeadroom.take(2), [450, 1570]);
        }
      });
      test('a failed minimum fit retries with host weights and scratch', () {
        common.searches.add(best_fit_status.BEST_FIT_STATUS_FAILURE);
        final result = fit();
        expect(result.fits, isTrue);
        expect(result.projector!.options.gpuDevice, isNull);
        expect(llama.placements, [1, 0]);
        expect(common.lastHeadroom.take(2), [100, 1570]);
        expect(result.usedBytes, 1570);
      });
      test('CPU-only execution starts on host', () {
        common.discovery = _prediction();
        expect(fit().fits, isTrue);
        expect(llama.placements, [0]);
        expect(common.lastHeadroom.first, 1570);
      });
      test('does not retry a hard fit error', () {
        common.searches.add(best_fit_status.BEST_FIT_STATUS_ERROR);
        expect(fit().status, BestFitStatus.error);
        expect(llama.placements, [1]);
      });
      test('the largest GPU fit wins', () {
        common.discovery = _prediction(
          nDevices: 2,
          devices: const [
            _DeviceMemory(name: 'GPU0', total: 1000),
            _DeviceMemory(name: 'GPU1', total: 2000),
            _DeviceMemory(name: 'Host', total: 8000),
          ],
        );
        final result = fit();
        expect(result.projector!.options.gpuDevice, 'GPU1');
        expect(llama.placements, [1, 2]);
        expect(common.lastHeadroom.take(3), [100, 550, 1220]);
      });
      test('rejects ambiguous names', () {
        common.discovery = _prediction(
          nDevices: 2,
          devices: const [
            _DeviceMemory(name: 'GPU0', total: 1000),
            _DeviceMemory(name: 'GPU0', total: 1000),
            _DeviceMemory(name: 'Host', total: 8000),
          ],
        );
        expect(fit().status, BestFitStatus.error);
        expect(llama.placements, isEmpty);
      });
      test('fails closed on unavailable or inconsistent native estimates', () {
        llama.available = false;
        expect(fit().status, BestFitStatus.error);
        llama
          ..available = true
          ..wrongDevice = true;
        expect(fit().status, BestFitStatus.error);
        llama.missingGpu = true;
        expect(fit().status, BestFitStatus.error);
        for (final count in [0, 100]) {
          llama.reportedCount = count;
          expect(fit().status, BestFitStatus.error);
        }
        expect(common.lastHeadroom, isEmpty);
      });
    });

    test('fitMaxContext applies model and context options', () {
      final common = _FakeBestFitBindings();
      final llama = FakeLlamaCppBindings();
      llama.contextParams.pipeline_parallel_typeAsInt =
          llama_pipeline_parallel_type.LLAMA_PIPELINE_PARALLEL_AUTO.value;
      BestFitClient(
        llamaBindings: llama,
        commonBindings: common,
      ).fitMaxContext(
        const LlamaFitMaxContextRequest(
          path: '/models/qwen.gguf',
          options: LlamaModelOptions(
            nGpuLayers: 12,
            mainGpu: 1,
            loadMode: LlamaLoadMode.mmapMlock,
            checkTensors: true,
          ),
          contextOptions: LlamaContextOptions(
            contextSize: 8192,
            nBatch: 1024,
            nThreads: 6,
            nThreadsBatch: 8,
            maxSequences: 3,
            useFlashAttn: true,
            useUnifiedKvCache: true,
          ),
          minContextSize: 2048,
          maxContextSize: 8192,
          margins: FitMargins(gpuShare: 0.1, hostShare: 0.15),
        ),
      );

      expect(common.discoveryContext!.n_ctx, 2048);
      expect(
        common.discoveryContext!.pipeline_parallel_type,
        llama_pipeline_parallel_type.LLAMA_PIPELINE_PARALLEL_DISABLED,
      );
      expect(
        common.lastContextParams!.pipeline_parallel_type,
        llama_pipeline_parallel_type.LLAMA_PIPELINE_PARALLEL_AUTO,
      );
      expect(common.discoveryModel!.main_gpu, 1);
      expect(common.discoveryModel!.n_gpu_layers, 12);
      expect(common.lastModelPath, '/models/qwen.gguf');
      expect(common.lastModelParams!.n_gpu_layers, 12);
      expect(common.lastModelParams!.main_gpu, 1);
      expect(
        common.lastModelParams!.load_mode,
        llama_load_mode.LLAMA_LOAD_MODE_MMAP_MLOCK,
      );
      expect(common.lastModelParams!.check_tensors, isTrue);
      expect(common.lastContextParams!.n_ctx, 8192);
      expect(common.lastContextParams!.n_batch, 1024);
      expect(common.lastContextParams!.n_ubatch, 1024);
      expect(common.lastContextParams!.n_threads, 6);
      expect(common.lastContextParams!.n_threads_batch, 8);
      expect(common.lastContextParams!.n_seq_max, 3);
      expect(common.lastContextParams!.kv_unified, isTrue);
      expect(
        common.lastContextParams!.flash_attn_typeAsInt,
        llama_flash_attn_type.LLAMA_FLASH_ATTN_TYPE_ENABLED.value,
      );
    });

    test(
      'fitMaxContext respects disabled flash attention and zero margins',
      () {
        final common = _FakeBestFitBindings();
        BestFitClient(
          llamaBindings: FakeLlamaCppBindings(),
          commonBindings: common,
        ).fitMaxContext(
          const LlamaFitMaxContextRequest(
            path: '/models/qwen.gguf',
            contextOptions: LlamaContextOptions(
              contextSize: 4096,
              nBatch: 512,
              nThreads: 4,
              nThreadsBatch: 4,
              useFlashAttn: false,
            ),
            minContextSize: 2048,
            maxContextSize: 4096,
            margins: FitMargins(gpuShare: 0, hostShare: 0),
          ),
        );

        expect(
          common.lastContextParams!.flash_attn_typeAsInt,
          llama_flash_attn_type.LLAMA_FLASH_ATTN_TYPE_DISABLED.value,
        );
        expect(common.lastHeadroom, everyElement(0));
      },
    );

    test('reserves host RAM directly after the selected discrete GPU', () {
      final common = _FakeBestFitBindings()
        ..discovery = _prediction(
          nDevices: 1,
          devices: const [
            _DeviceMemory(name: 'Vulkan0', total: 17095983104),
            _DeviceMemory(name: 'Host (CPU)', total: 64883101696),
          ],
        );

      expect(predict(common).fits, isTrue);
      expect(common.lastHeadroom.take(2), [1709598310, 9732465254]);
    });

    test('a CPU-only model gets the host margin in slot zero', () {
      final common = _FakeBestFitBindings();

      expect(predict(common).fits, isTrue);
      expect(common.lastHeadroom.first, 1200);
    });

    test('keeps the model device order and applies the host margin last', () {
      final common = _FakeBestFitBindings()
        ..discovery = _prediction(
          nDevices: 2,
          devices: const [
            _DeviceMemory(name: 'GPU1', total: 3000),
            _DeviceMemory(name: 'GPU0', total: 5000),
            _DeviceMemory(name: 'Host', total: 8000),
          ],
        );

      expect(predict(common).fits, isTrue);
      expect(common.lastHeadroom.take(3), [300, 500, 1200]);
    });

    test('rejects a device swap even with identical memory totals', () {
      const first = _DeviceMemory(name: 'GPU0', total: 1000);
      const second = _DeviceMemory(name: 'GPU1', total: 1000);
      const host = _DeviceMemory(name: 'Host', total: 8000);
      final common = _FakeBestFitBindings()
        ..discovery = _prediction(
          nDevices: 2,
          devices: const [first, second, host],
        )
        ..maxContextResult = _maxContextResult(
          prediction: _prediction(
            nDevices: 2,
            devices: const [second, first, host],
          ),
        );

      expect(predict(common).status, BestFitStatus.error);
    });

    test('rejects a changed device count', () {
      final common = _FakeBestFitBindings()
        ..maxContextResult = _maxContextResult(
          prediction: _prediction(
            nDevices: 1,
            devices: const [
              _DeviceMemory(name: 'GPU0', total: 1000),
              _DeviceMemory(name: 'Host', total: 8000),
            ],
          ),
        );

      expect(predict(common).status, BestFitStatus.error);
    });

    test('rejects a changed total even when the name is unchanged', () {
      final common = _FakeBestFitBindings()
        ..maxContextResult = _maxContextResult(
          prediction: _prediction(
            devices: const [_DeviceMemory(name: 'Host', total: 9000)],
          ),
        );

      expect(predict(common).status, BestFitStatus.error);
    });

    test('a changed layout cannot be mistaken for insufficient memory', () {
      final common = _FakeBestFitBindings()
        ..maxContextResult = _maxContextResult(
          status: best_fit_status.BEST_FIT_STATUS_FAILURE,
          prediction: _prediction(devices: const []),
        );

      expect(predict(common).status, BestFitStatus.error);
    });

    test('a silent discovery error still gives the caller a reason', () {
      final common = _FakeBestFitBindings()
        ..discovery = _prediction(
          status: best_fit_status.BEST_FIT_STATUS_ERROR,
        );

      expect(predict(common).errorMessage, isNotEmpty);
      expect(common.lastHeadroom, isEmpty);
    });

    test('a failed prediction stops before the context search', () {
      final common = _FakeBestFitBindings()
        ..discovery = _prediction(
          status: best_fit_status.BEST_FIT_STATUS_ERROR,
          errorMessage: 'unreadable model',
        );

      final result = predict(common);
      expect(result.status, BestFitStatus.error);
      expect(result.errorMessage, 'unreadable model');
      expect(common.lastHeadroom, isEmpty);
    });

    test('rejects missing and invalid native layouts before searching', () {
      for (final count in [-1, 0, BEST_FIT_MAX_DEVICES + 1]) {
        final common = _FakeBestFitBindings()
          ..discovery = _prediction(nDevices: count, devices: const []);

        expect(predict(common).status, BestFitStatus.error);
        expect(common.lastHeadroom, isEmpty);
      }
    });

    test('fitMaxContext maps native errors and messages', () {
      final common = _FakeBestFitBindings()
        ..maxContextResult = _maxContextResult(
          status: best_fit_status.BEST_FIT_STATUS_ERROR,
          errorMessage: 'failed to load model',
        );
      final result = predict(common);

      expect(result.status, BestFitStatus.error);
      expect(result.fits, isFalse);
      expect(result.errorMessage, 'failed to load model');
    });

    test('fitMaxContext maps native max context result', () {
      final common = _FakeBestFitBindings()
        ..discovery = _prediction(
          nDevices: 1,
          devices: const [
            _DeviceMemory(name: 'MTL0', total: 4000),
            _DeviceMemory(name: 'CPU', total: 6000),
          ],
        )
        ..maxContextResult = _maxContextResult(
          chosenContext: 16384,
          iterations: 4,
          prediction: _prediction(
            nDevices: 1,
            devices: const [
              _DeviceMemory(name: 'MTL0', free: 2000, total: 4000, used: 1200),
              _DeviceMemory(name: 'CPU', free: 3000, total: 6000, used: 700),
            ],
          ),
        );
      final result = predict(common);

      expect(result.status, BestFitStatus.success);
      expect(result.fits, isTrue);
      expect(result.chosenContextSize, 16384);
      expect(result.usedBytes, 1900);
      expect(
        result.devices.map(
          (device) => [
            device.name,
            device.usedBytes,
            device.freeBytes,
            device.totalBytes,
          ],
        ),
        [
          ['MTL0', 1200, 2000, 4000],
          ['CPU', 700, 3000, 6000],
        ],
      );
      expect(result.nIterations, 4);
      expect(common.lastMinContextSize, 2048);
      expect(common.lastMaxContextSize, 32768);
      expect(common.lastHeadroom.take(2), [400, 900]);
      expect(common.lastContextParams!.n_seq_max, 2);
    });

    test('fitMaxContext maps native minimum-fit failures', () {
      final common = _FakeBestFitBindings()
        ..maxContextResult = _maxContextResult(
          status: best_fit_status.BEST_FIT_STATUS_FAILURE,
          iterations: 1,
          errorMessage: 'model does not fit',
          prediction: _prediction(
            status: best_fit_status.BEST_FIT_STATUS_FAILURE,
          ),
        );
      final result = predict(common);

      expect(result.status, BestFitStatus.failure);
      expect(result.fits, isFalse);
      expect(result.errorMessage, 'model does not fit');
    });
  });
}

final class _FakeBestFitBindings extends FakeLlamaCppBindingsStubs {
  final searches = <best_fit_status>[];
  int calls = 0;
  best_fit_max_ctx_result? maxContextResult;
  late best_fit_prediction discovery = _prediction();
  llama_context_params? discoveryContext;
  llama_model_params? discoveryModel;

  @override
  best_fit_prediction best_fit_predict(
    Pointer<Char> pathModel,
    Pointer<llama_model_params> modelParams,
    Pointer<llama_context_params> contextParams,
  ) {
    discoveryContext = _copyContextParams(contextParams.ref);
    discoveryModel = _copyModelParams(modelParams.ref);
    return discovery;
  }

  String? lastModelPath;
  llama_model_params? lastModelParams;
  llama_context_params? lastContextParams;
  int? lastMinContextSize;
  int? lastMaxContextSize;
  List<int> lastHeadroom = const [];

  @override
  best_fit_max_ctx_result best_fit_max_ctx(
    Pointer<Char> pathModel,
    Pointer<llama_model_params> modelParams,
    Pointer<llama_context_params> contextParams,
    Pointer<Size> headroomPerDevice,
    int minContextSize,
    int maxContextSize,
  ) {
    lastModelPath = pathModel.cast<Utf8>().toDartString();
    lastModelParams = _copyModelParams(modelParams.ref);
    lastContextParams = _copyContextParams(contextParams.ref);
    lastMinContextSize = minContextSize;
    lastMaxContextSize = maxContextSize;
    lastHeadroom = [
      for (var index = 0; index <= BEST_FIT_MAX_DEVICES; index += 1)
        headroomPerDevice[index],
    ];
    return maxContextResult ??
        _maxContextResult(
          status: searches.isEmpty
              ? best_fit_status.BEST_FIT_STATUS_SUCCESS
              : searches.removeAt(0),
          chosenContext: ++calls * 2048,
          prediction: discovery,
        );
  }
}

llama_model_params _copyModelParams(llama_model_params source) {
  final ptr = calloc<llama_model_params>()..ref = source;
  addTearDown(() => calloc.free(ptr));
  return ptr.ref;
}

llama_context_params _copyContextParams(llama_context_params source) {
  final ptr = calloc<llama_context_params>()..ref = source;
  addTearDown(() => calloc.free(ptr));
  return ptr.ref;
}

best_fit_prediction _prediction({
  best_fit_status status = best_fit_status.BEST_FIT_STATUS_SUCCESS,
  int nDevices = 0,
  List<_DeviceMemory> devices = const [
    _DeviceMemory(name: 'Host', total: 8000),
  ],
  String errorMessage = '',
}) {
  final ptr = calloc<best_fit_prediction>();
  addTearDown(() => calloc.free(ptr));
  ptr.ref
    ..statusAsInt = status.value
    ..n_devices = nDevices;
  for (var index = 0; index < devices.length; index += 1) {
    final device = devices[index];
    _writeCharArray(ptr.ref.devices[index].name, device.name);
    ptr.ref.devices[index]
      ..free_bytes = device.free
      ..total_bytes = device.total
      ..total_used_bytes = device.used;
  }
  _writeCharArray(ptr.ref.error_msg, errorMessage);
  return ptr.ref;
}

best_fit_max_ctx_result _maxContextResult({
  best_fit_status status = best_fit_status.BEST_FIT_STATUS_SUCCESS,
  int chosenContext = 0,
  int iterations = 0,
  best_fit_prediction? prediction,
  String errorMessage = '',
}) {
  final ptr = calloc<best_fit_max_ctx_result>();
  addTearDown(() => calloc.free(ptr));
  ptr.ref
    ..statusAsInt = status.value
    ..n_ctx_chosen = chosenContext
    ..n_iterations = iterations
    ..prediction_at_chosen = prediction ?? _prediction();
  _writeCharArray(ptr.ref.error_msg, errorMessage);
  return ptr.ref;
}

final class _DeviceMemory {
  const _DeviceMemory({
    required this.name,
    required this.total,
    this.free = 0,
    this.used = 0,
  });

  final String name;
  final int free;
  final int total;
  final int used;
}

void _writeCharArray(Array<Char> target, String value) {
  final bytes = utf8.encode(value);
  final count = bytes.length < 255 ? bytes.length : 255;
  for (var index = 0; index < count; index += 1) {
    target[index] = bytes[index];
  }
  target[count] = 0;
}
