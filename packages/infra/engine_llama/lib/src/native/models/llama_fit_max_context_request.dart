import 'package:engine_llama/src/native/models/llama_context_options.dart';
import 'package:engine_llama/src/native/models/llama_model_options.dart';

/// Fractions of total memory to keep free on each selected GPU and the host.
final class FitMargins {
  const FitMargins({required this.gpuShare, required this.hostShare})
    : assert(gpuShare >= 0 && gpuShare <= 1, 'Invalid GPU margin.'),
      assert(hostShare >= 0 && hostShare <= 1, 'Invalid host margin.');

  final double gpuShare;
  final double hostShare;
}

/// Inputs shared by device discovery and the context-size search.
final class LlamaFitMaxContextRequest {
  const LlamaFitMaxContextRequest({
    required this.path,
    required this.contextOptions,
    required this.minContextSize,
    required this.maxContextSize,
    required this.margins,
    this.projectorPath,
    this.options = const LlamaModelOptions(),
  });

  final String path;
  final LlamaModelOptions options;
  final LlamaContextOptions contextOptions;
  final int minContextSize;
  final int maxContextSize;
  final FitMargins margins;
  final String? projectorPath;
}
