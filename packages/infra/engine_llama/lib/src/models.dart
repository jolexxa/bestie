import 'package:engine_llama/src/context/llama_context.dart';
import 'package:engine_llama/src/native/models/models.dart';
import 'package:engine_protocol/engine_protocol.dart';

export 'native/models/models.dart';

final class LlamaModelLoadRequest {
  const LlamaModelLoadRequest({
    required this.path,
    this.options = const LlamaModelOptions(),
  });

  final String path;
  final LlamaModelOptions options;
}

sealed class LlamaDeviceInfoResult {
  const LlamaDeviceInfoResult();
}

final class LlamaDeviceInfoSucceeded extends LlamaDeviceInfoResult {
  const LlamaDeviceInfoSucceeded(this.devices);

  final List<LlamaDeviceInfo> devices;
}

final class LlamaDeviceInfoFailed extends LlamaDeviceInfoResult {
  const LlamaDeviceInfoFailed({
    required this.message,
    required this.stackTrace,
  });

  final String message;
  final String stackTrace;
}

sealed class LlamaFitMaxContextResult {
  const LlamaFitMaxContextResult();
}

final class LlamaFitMaxContextSucceeded extends LlamaFitMaxContextResult {
  const LlamaFitMaxContextSucceeded(this.result);

  final BestFitMaxContextResult result;
}

final class LlamaFitMaxContextFailed extends LlamaFitMaxContextResult {
  const LlamaFitMaxContextFailed({
    required this.message,
    required this.stackTrace,
  });

  final String message;
  final String stackTrace;
}

final class LlamaCreateContextRequest {
  const LlamaCreateContextRequest({
    required this.options,
    this.projector,
  });

  final LlamaContextOptions options;
  final ProjectorOptions? projector;
}

sealed class LlamaCreateContextResult {
  const LlamaCreateContextResult();
}

final class LlamaCreateContextSucceeded extends LlamaCreateContextResult {
  const LlamaCreateContextSucceeded(this.context, {this.preparer});
  final PromptPreparer? preparer;

  final SnapshotContext context;
}

final class LlamaCreateContextFailed extends LlamaCreateContextResult {
  const LlamaCreateContextFailed({
    required this.message,
    required this.stackTrace,
  });

  final String message;
  final String stackTrace;
}
