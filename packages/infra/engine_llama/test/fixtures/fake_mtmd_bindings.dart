// Match the generated C signatures.
// ignore_for_file: non_constant_identifier_names
import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';
import 'fake_bindings.dart';

base class FakeMtmdBindings extends FakeLlamaCppBindings {
  bool available = true;
  bool vision = true;
  bool openFails = false;
  bool shared = false;
  bool integrated = false;
  bool wrongDevice = false;
  bool missingGpu = false;
  int? reportedCount;
  int freed = 0;
  int threads = 0;
  bool warmed = false;
  String? opened;
  final placements = <int>[];

  @override
  ggml_backend_dev_t ggml_backend_dev_by_name(Pointer<Char> name) => available
      ? Pointer.fromAddress(name.cast<Utf8>().toDartString() == 'GPU1' ? 2 : 1)
      : nullptr;

  @override
  void ggml_backend_dev_get_props(
    ggml_backend_dev_t dev,
    Pointer<ggml_backend_dev_props> props,
  ) {
    props.ref.typeAsInt =
        (dev.address == 3
                ? ggml_backend_dev_type.GGML_BACKEND_DEVICE_TYPE_CPU
                : integrated
                ? ggml_backend_dev_type.GGML_BACKEND_DEVICE_TYPE_IGPU
                : ggml_backend_dev_type.GGML_BACKEND_DEVICE_TYPE_GPU)
            .value;
    props.ref.caps.buffer_from_host_ptr = shared;
  }

  @override
  mtmd_context_params mtmd_context_params_default() =>
      Struct.create<mtmd_context_params>();

  @override
  int mtmd_get_memory_usage_by_device(
    Pointer<Char> path,
    mtmd_context_params params,
    Pointer<mtmd_device_memory> devices,
    int capacity,
    Pointer<Int> limit,
    Pointer<Bool> nonCausal,
  ) {
    placements.add(params.device.address);
    devices[0]
      ..device = Pointer.fromAddress(3)
      ..bytes = 20;
    devices[1]
      ..device = params.use_gpu && !missingGpu
          ? (wrongDevice ? Pointer.fromAddress(4) : params.device)
          : nullptr
      ..bytes = 350;
    return reportedCount ?? 2;
  }

  @override
  Pointer<mtmd_context> mtmd_init_from_file(
    Pointer<Char> path,
    Pointer<llama_model> model,
    mtmd_context_params params,
  ) {
    opened = path.cast<Utf8>().toDartString();
    threads = params.n_threads;
    warmed = params.warmup;
    return openFails ? nullptr : Pointer.fromAddress(123);
  }

  @override
  bool mtmd_support_vision(Pointer<mtmd_context> ctx) => vision;

  @override
  void mtmd_free(Pointer<mtmd_context> ctx) => freed++;
}
