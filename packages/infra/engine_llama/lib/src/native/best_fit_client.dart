import 'dart:convert';
import 'dart:ffi';

import 'package:engine_llama/src/native/llama_native_params.dart';
import 'package:engine_llama/src/native/llama_projector.dart';
import 'package:engine_llama/src/native/models/models.dart';
import 'package:ffi/ffi.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';

/// Native fit prediction client.
// ignore: one_member_abstracts, a seam so callers can mock the native predictor.
abstract interface class BestFitApi {
  /// Predicts the largest context within the requested limits and margins.
  BestFitMaxContextResult fitMaxContext(LlamaFitMaxContextRequest request);
}

/// Client for the fork's native best_fit prediction APIs.
final class BestFitClient implements BestFitApi {
  /// Creates a best_fit client from llama.cpp bindings.
  const BestFitClient({
    required LlamaCppBindings llamaBindings,
    required LlamaCppBindings commonBindings,
  }) : _llamaBindings = llamaBindings,
       _commonBindings = commonBindings;

  final LlamaCppBindings _llamaBindings;
  final LlamaCppBindings _commonBindings;

  @override
  BestFitMaxContextResult fitMaxContext(
    LlamaFitMaxContextRequest request,
  ) => using((arena) {
    final path = request.path.toNativeUtf8(allocator: arena).cast<Char>();
    final model = arena<llama_model_params>()
      ..ref = _llamaBindings.modelParamsFor(request.options);
    final context = arena<llama_context_params>();
    final options = _llamaBindings.contextParamsFor(request.contextOptions);
    context.ref = options;
    // Discover the model's device order without probing physical allocations
    // for pipeline parallelism on multi-GPU systems.
    context.ref
      ..n_ctx = request.minContextSize
      ..pipeline_parallel_typeAsInt =
          llama_pipeline_parallel_type.LLAMA_PIPELINE_PARALLEL_DISABLED.value;
    final prediction = _commonBindings.best_fit_predict(path, model, context);
    if (prediction.status != best_fit_status.BEST_FIT_STATUS_SUCCESS) {
      return _error(_arrayToString(prediction.error_msg, 256));
    }
    final devices = _devicesOf(prediction);
    if (devices.isEmpty) {
      return _error('The model did not report a valid device layout.');
    }

    context.ref = options;
    BestFitMaxContextResult search(ProjectorMemory? projector) {
      final headroom = arena<Size>(BEST_FIT_MAX_DEVICES + 1);
      for (var i = 0; i < devices.length; i++) {
        final device = devices[i];
        final host = i == devices.length - 1;
        final share = host
            ? request.margins.hostShare
            : request.margins.gpuShare;
        final reservation = host
            ? projector?.hostReservation
            : projector?.onGpu(device.name);
        headroom[i] = (device.totalBytes * share).round() + (reservation ?? 0);
      }
      final result = _commonBindings.best_fit_max_ctx(
        path,
        model,
        context,
        headroom,
        request.minContextSize,
        request.maxContextSize,
      );
      final status = _statusFor(result.status);
      final fitted = _devicesOf(result.prediction_at_chosen, projector);
      if (status != BestFitStatus.error && !_sameLayout(devices, fitted)) {
        return _error('The model device layout changed during fitting.');
      }
      return BestFitMaxContextResult(
        status: status,
        chosenContextSize: result.n_ctx_chosen,
        devices: fitted,
        nIterations: result.n_iterations,
        errorMessage: _arrayToString(result.error_msg, 256),
        projector: projector,
      );
    }

    final projectorPath = request.projectorPath;
    if (projectorPath == null) return search(null);
    final gpus = devices
        .take(devices.length - 1)
        .map((device) => device.name)
        .toSet();
    if (gpus.length != devices.length - 1) {
      return _error('The model has ambiguous GPU names.');
    }
    BestFitMaxContextResult attempt(String? gpu) {
      final candidate = ProjectorOptions(
        path: projectorPath,
        threads: request.contextOptions.nThreads,
        gpuDevice: gpu,
      );
      return switch (_llamaBindings.estimateProjector(candidate)) {
        ProjectorEstimateFailed(:final message) => _error(message),
        final ProjectorMemory estimate => search(estimate),
      };
    }

    BestFitMaxContextResult? best;
    for (final gpu in gpus) {
      final result = attempt(gpu);
      if (result.status == BestFitStatus.error) return result;
      if (result.fits &&
          (best == null || result.chosenContextSize > best.chosenContextSize)) {
        best = result;
      }
    }
    return best ?? attempt(null);
  });
}

BestFitMaxContextResult _error(String message) => BestFitMaxContextResult(
  status: BestFitStatus.error,
  chosenContextSize: 0,
  devices: const [],
  nIterations: 0,
  errorMessage: message.isEmpty
      ? 'Could not predict the model device layout.'
      : message,
);

bool _sameLayout(
  List<BestFitDeviceUsage> expected,
  List<BestFitDeviceUsage> actual,
) {
  if (expected.length != actual.length) return false;
  for (var i = 0; i < expected.length; i++) {
    if (expected[i].name != actual[i].name ||
        expected[i].totalBytes != actual[i].totalBytes) {
      return false;
    }
  }
  return true;
}

BestFitStatus _statusFor(best_fit_status status) => switch (status) {
  best_fit_status.BEST_FIT_STATUS_SUCCESS => BestFitStatus.success,
  best_fit_status.BEST_FIT_STATUS_FAILURE => BestFitStatus.failure,
  best_fit_status.BEST_FIT_STATUS_ERROR => BestFitStatus.error,
};

List<BestFitDeviceUsage> _devicesOf(
  best_fit_prediction prediction, [
  ProjectorMemory? projector,
]) {
  final host = prediction.n_devices;
  if (host < 0 ||
      host > BEST_FIT_MAX_DEVICES ||
      prediction.devices[host].name[0] == 0) {
    return const [];
  }
  return List.generate(host + 1, (index) {
    final device = prediction.devices[index];
    final name = _arrayToString(device.name, 128);
    final bytes = index == host ? projector?.hostBytes : projector?.onGpu(name);
    return BestFitDeviceUsage(
      name: name,
      projectorBytes: bytes ?? 0,
      usedBytes: device.total_used_bytes + (bytes ?? 0),
      freeBytes: device.free_bytes,
      totalBytes: device.total_bytes,
    );
  });
}

String _arrayToString(Array<Char> chars, int length) {
  final bytes = <int>[];
  for (var index = 0; index < length; index += 1) {
    final byte = chars[index] & 0xff;
    if (byte == 0) break;
    bytes.add(byte);
  }
  return bytes.isEmpty ? '' : utf8.decode(bytes, allowMalformed: true);
}
