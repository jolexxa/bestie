import 'dart:isolate';

import 'package:asset_download_repository/src/asset_download_repository.dart';
import 'package:gguf_io/gguf_io.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';

@model
sealed class InstallationResult {
  const InstallationResult();
}

@model
final class InstallationComplete extends InstallationResult {
  const InstallationComplete();
}

@model
final class InstallationFailed extends InstallationResult {
  const InstallationFailed(this.message);

  final String message;
}

/// Checks verified components before publishing a model the engine can load.
@PartOf(AssetDownloadRepository)
class ModelInstaller {
  const ModelInstaller(this._reader, this._writer);

  final GgufReader _reader;
  final GgufWriter _writer;

  Future<InstallationResult> install(GgufAssembly assembly) =>
      Isolate.run(() => assemble(assembly));

  InstallationResult assemble(GgufAssembly assembly) => switch (assembly) {
    SingleGguf() || ShardedGguf() => const InstallationComplete(),
    GgufWithEngram() => _installTable(assembly),
  };

  InstallationResult _installTable(GgufWithEngram assembly) {
    final GgufHeader main;
    switch (_reader.read(assembly.first.path)) {
      case GgufRead(:final header):
        main = header;
      case GgufUnreadable(:final reason) || GgufMalformed(:final reason):
        return InstallationFailed(reason);
    }
    final GgufHeader source;
    switch (_reader.read(assembly.table)) {
      case GgufRead(:final header):
        source = header;
      case GgufUnreadable(:final reason) || GgufMalformed(:final reason):
        return InstallationFailed(reason);
    }
    if (!_compatible(main, source)) {
      return const InstallationFailed(
        'The embedding table does not match the Qwen4 model.',
      );
    }
    final result = _writer.writeShard(
      source: assembly.table,
      destination: assembly.destination,
      header: source,
      split: GgufSplit(
        index: 1,
        count: 2,
        tensorCount: main.tensors.length + 1,
      ),
    );
    return switch (result) {
      GgufWritten() => const InstallationComplete(),
      GgufInvalidSplit() => const InstallationFailed(
        'The embedding table has invalid split metadata.',
      ),
      GgufWriteFailed(:final message) => InstallationFailed(message),
    };
  }

  static const _tensor = 'per_layer_token_embd.weight';

  bool _compatible(GgufHeader main, GgufHeader source) {
    final tensor = source.tensors.singleOrNull;
    if (main.architecture != 'qwen4exp' ||
        main.splitCount != 2 ||
        main.splitIndex != 0 ||
        main.splitTensorCount != main.tensors.length + 1 ||
        main.tensors.any((t) => t.name == _tensor) ||
        source.architecture != null ||
        source.isBigEndian != main.isBigEndian ||
        source.splitIndex != 0 ||
        source.splitCount != 1 ||
        tensor == null ||
        tensor.name != _tensor ||
        tensor.dimensions.length != 2 ||
        tensor.dimensions.first !=
            main.intValue('qwen4exp.embedding_length_per_layer_input')) {
      return false;
    }
    final offsets = main.metadata['qwen4exp.ple.head_offsets'];
    final sizes = main.metadata['qwen4exp.ple.head_vocab_sizes'];
    if (offsets is! GgufArray ||
        sizes is! GgufArray ||
        offsets.elements.isEmpty ||
        offsets.elements.length != sizes.elements.length) {
      return false;
    }
    for (var i = 0; i < offsets.elements.length; i++) {
      final start = offsets.elements[i];
      final size = sizes.elements[i];
      if (start is! GgufInteger ||
          size is! GgufInteger ||
          start.value < 0 ||
          size.value <= 0 ||
          start.value > tensor.dimensions.last - size.value) {
        return false;
      }
    }
    return true;
  }
}
