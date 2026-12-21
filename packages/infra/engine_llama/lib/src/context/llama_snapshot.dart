part of 'llama_context_engine.dart';

sealed class LlamaSnapshotResult {
  const LlamaSnapshotResult();
}

final class LlamaSnapshotFailed extends LlamaSnapshotResult {
  const LlamaSnapshotFailed(this.message);
  final String message;
}

final class _SavedSequence {
  const _SavedSequence(this.min, this.max, this.sampler);
  final int min;
  final int max;
  final LlamaSamplerChain sampler;
}

/// Keeps independent CPU sampler chains, including RNG and penalty history.
/// Failed restores leave the snapshot intact for a fresh attempt.
class LlamaSnapshot extends LlamaSnapshotResult {
  LlamaSnapshot._(
    this._client,
    this._envelope,
    this._buffer,
    this._sequences,
    this._generation,
    this._encoder,
  );

  final LlamaClientApi _client;
  final ContextEnvelope _envelope;
  final LlamaStateBuffer _buffer;
  final Map<SequenceId, _SavedSequence> _sequences;
  final int _generation;
  final EncoderIdentity? _encoder;
  bool _disposed = false;

  int get bytes => _buffer.length;

  bool _compatible(ContextEnvelope other) =>
      _envelope.contextSize == other.contextSize &&
      _envelope.perSequenceLimit == other.perSequenceLimit &&
      _envelope.maxSequences == other.maxSequences &&
      _envelope.maxBatchTokens == other.maxBatchTokens &&
      _envelope.microBatchTokens == other.microBatchTokens &&
      _envelope.nSwa == other.nSwa &&
      _envelope.isRecurrent == other.isRecurrent;

  /// Only restore into a fresh context created with the original weights,
  /// projector and parameters. Discard the target after any failure.
  bool restoreInto(LlamaContextEngine target) {
    if (_disposed ||
        target._disposed ||
        target._sequences.isNotEmpty ||
        !identical(target._client, _client) ||
        !_compatible(target.envelope) ||
        !_buffer.restore(target._context)) {
      return false;
    }
    for (final entry in _sequences.entries) {
      final id = entry.key;
      if (_client.sequencePositionMin(target._context, id) != entry.value.min ||
          _client.sequencePositionMax(target._context, id) != entry.value.max) {
        return false;
      }
    }
    final encoder = _encoder;
    if (encoder == null
        ? target.projector != null
        : target.projector?.restoreIdentity(encoder) != true) {
      return false;
    }
    target._logitsGeneration = _generation;
    for (final entry in _sequences.entries) {
      target._createSequence(entry.key, entry.value.sampler.clone());
    }
    return true;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _buffer.dispose();
    for (final sequence in _sequences.values) {
      sequence.sampler.dispose();
    }
    _sequences.clear();
  }
}
