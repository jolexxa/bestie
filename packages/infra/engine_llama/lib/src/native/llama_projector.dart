import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:engine_llama/src/native/models/models.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:ffi/ffi.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';

part 'llama_image_input.dart';
part 'llama_image_decode.dart';

extension ProjectorNativeParams on LlamaCppBindings {
  mtmd_context_params? projectorParams(ProjectorOptions options, Arena arena) {
    final gpu = options.gpuDevice;
    final params = mtmd_context_params_default()
      ..n_threads = options.threads
      ..warmup = true
      ..use_gpu = gpu != null;
    if (gpu != null) {
      final device = ggml_backend_dev_by_name(
        gpu.toNativeUtf8(allocator: arena).cast(),
      );
      if (device == nullptr) return null;
      params.device = device;
    }
    return params;
  }

  ProjectorEstimate estimateProjector(ProjectorOptions options) => using((
    arena,
  ) {
    final params = projectorParams(options, arena);
    if (params == null) {
      return const ProjectorEstimateFailed(
        'The projector device is unavailable.',
      );
    }
    // Host weights can have a null device in addition to CPU scratch buffers.
    const capacity = BEST_FIT_MAX_DEVICES + 2;
    final devices = arena<mtmd_device_memory>(capacity);
    final count = mtmd_get_memory_usage_by_device(
      options.path.toNativeUtf8(allocator: arena).cast(),
      params,
      devices,
      capacity,
      nullptr,
      nullptr,
    );
    if (count < 1 || count > capacity) {
      return const ProjectorEstimateFailed(
        'Could not estimate projector memory.',
      );
    }
    var host = 0;
    var gpu = 0;
    var shared = false;
    final props = arena<ggml_backend_dev_props>();
    for (var i = 0; i < count; i++) {
      final device = devices[i].device;
      if (device != nullptr) ggml_backend_dev_get_props(device, props);
      if (device == nullptr ||
          props.ref.type ==
              ggml_backend_dev_type.GGML_BACKEND_DEVICE_TYPE_CPU) {
        host += devices[i].bytes;
      } else if (device == params.device) {
        gpu += devices[i].bytes;
        shared =
            props.ref.type ==
                ggml_backend_dev_type.GGML_BACKEND_DEVICE_TYPE_IGPU ||
            props.ref.caps.buffer_from_host_ptr;
      } else {
        return const ProjectorEstimateFailed('Unexpected projector device.');
      }
    }
    if (params.use_gpu && gpu == 0) {
      return const ProjectorEstimateFailed(
        'The projector could not use the selected GPU.',
      );
    }
    return ProjectorMemory(
      options: options,
      hostBytes: host,
      gpuBytes: gpu,
      shared: shared,
    );
  });
}

sealed class OpenProjectorResult {
  const OpenProjectorResult();
}

final class ProjectorOpenFailed extends OpenProjectorResult {
  const ProjectorOpenFailed(this.message);
  final String message;
}

final class ProjectorOpened extends OpenProjectorResult {
  const ProjectorOpened(this.projector);
  final LlamaProjector projector;
}

/// A cached image prefix belongs to one fitted projector configuration.
final class EncoderIdentity {
  const EncoderIdentity._(this._options, this._id);
  final ProjectorOptions _options;
  final String _id;
}

/// One context's vision encoder. The backing language model must outlive it.
final class LlamaProjector implements PromptPreparer {
  LlamaProjector._(
    this._bindings,
    this._handle,
    this._encodeBatch,
    this._options,
  );
  final ProjectorOptions _options;
  final Future<int> Function(int)? _encodeBatch;

  final LlamaCppBindings _bindings;
  final Pointer<mtmd_context> _handle;
  var _disposed = false;

  static int _nextId = 0;
  var _encoderId = 'mtmd-${_nextId++}';

  EncoderIdentity get identity => EncoderIdentity._(_options, _encoderId);

  bool restoreIdentity(EncoderIdentity identity) {
    if (!identical(identity._options, _options)) return false;
    _encoderId = identity._id;
    return true;
  }

  @override
  PreparePromptResult prepare(List<PromptPart> parts, {required bool addBos}) {
    if (_disposed) return const PromptPreparationFailed('Projector closed.');
    return using((arena) => _ImageInput(this, arena).prepare(parts, addBos));
  }

  static OpenProjectorResult open(
    LlamaCppBindings bindings,
    LlamaModelHandle model,
    ProjectorOptions options, {
    Future<int> Function(int)? encodeBatch,
  }) => using((arena) {
    final params = bindings.projectorParams(options, arena);
    if (params == null) {
      return const ProjectorOpenFailed(
        'The fitted projector device is unavailable.',
      );
    }
    final handle = bindings.mtmd_init_from_file(
      options.path.toNativeUtf8(allocator: arena).cast(),
      model.pointer,
      params,
    );
    if (handle == nullptr) {
      return const ProjectorOpenFailed(
        'Could not load the projector with this model.',
      );
    }
    if (!bindings.mtmd_support_vision(handle)) {
      bindings.mtmd_free(handle);
      return const ProjectorOpenFailed(
        'The selected projector does not support images.',
      );
    }
    return ProjectorOpened(
      LlamaProjector._(
        bindings,
        handle,
        options.gpuDevice == null ? encodeBatch : null,
        options,
      ),
    );
  });

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _bindings.mtmd_free(_handle);
  }
}
