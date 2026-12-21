import 'dart:convert';
import 'dart:ffi';

import 'package:engine_llama/src/native/llama_native_params.dart';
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

    final headroom = arena<Size>(BEST_FIT_MAX_DEVICES + 1);
    for (var i = 0; i < devices.length; i++) {
      final share = i == devices.length - 1
          ? request.margins.hostShare
          : request.margins.gpuShare;
      headroom[i] = (devices[i].totalBytes * share).round();
    }
    context.ref = options;
    final result = _commonBindings.best_fit_max_ctx(
      path,
      model,
      context,
      headroom,
      request.minContextSize,
      request.maxContextSize,
    );
    final status = _statusFor(result.status);
    final fitted = _devicesOf(result.prediction_at_chosen);
    if (status != BestFitStatus.error && !_sameLayout(devices, fitted)) {
      return _error('The model device layout changed during fitting.');
    }
    return BestFitMaxContextResult(
      status: status,
      chosenContextSize: result.n_ctx_chosen,
      devices: fitted,
      nIterations: result.n_iterations,
      errorMessage: _arrayToString(result.error_msg, 256),
    );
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

List<BestFitDeviceUsage> _devicesOf(best_fit_prediction prediction) {
  final host = prediction.n_devices;
  if (host < 0 ||
      host > BEST_FIT_MAX_DEVICES ||
      prediction.devices[host].name[0] == 0) {
    return const [];
  }
  return [
    for (var index = 0; index <= host; index++)
      BestFitDeviceUsage(
        name: _arrayToString(prediction.devices[index].name, 128),
        usedBytes: prediction.devices[index].total_used_bytes,
        freeBytes: prediction.devices[index].free_bytes,
        totalBytes: prediction.devices[index].total_bytes,
      ),
  ];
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
