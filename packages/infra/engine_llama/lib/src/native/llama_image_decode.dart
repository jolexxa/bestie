part of 'llama_projector.dart';

/// The worker borrows a single batch. Only a library path and a native
/// address cross the isolate boundary.
final class CpuBatchEncoder {
  const CpuBatchEncoder(this.path);
  final String path;
  Future<int> call(int address) => _encode(path, address);

  // coverage:ignore-start
  static Future<int> _encode(String path, int address) => Isolate.run(() {
    final library = DynamicLibrary.open(path);
    try {
      return LlamaCppBindings(
        library,
      ).mtmd_batch_encode(Pointer.fromAddress(address));
    } finally {
      library.close();
    }
  }, debugName: 'bestie-image-encoder');
  // coverage:ignore-end
}

sealed class ImageDecodeResult {
  const ImageDecodeResult();
}

final class ImageDecoded extends ImageDecodeResult {
  const ImageDecoded(this.nextPosition);
  final int nextPosition;
}

final class ImageDecodeFailed extends ImageDecodeResult {
  const ImageDecodeFailed(this.message);
  final String message;
}

extension ImageDecoder on LlamaProjector {
  ImageDecodeResult decodeImage({
    required LlamaContextHandle context,
    required ContextEnvelope envelope,
    required PrefillRequest request,
    required bool Function() cancelled,
  }) {
    final resources = request.resources;
    final span = request.embedding!;
    if (_disposed ||
        resources is! _LlamaEmbeddings ||
        resources.disposed ||
        resources.owner != this ||
        resources.spans[span.start]?.matches(span) != true) {
      return const ImageDecodeFailed('Missing or stale image input.');
    }
    final chunk = resources.images[span.start]!;
    final rows = span.extent.tokenCount;
    if (_bindings.mtmd_decode_use_non_causal(_handle, chunk) &&
        (rows > envelope.microBatchTokens || rows > envelope.maxBatchTokens)) {
      return const ImageDecodeFailed(
        'Non-causal image exceeds a single micro-batch.',
      );
    }
    final batch = resources.batches.remove(span.start);
    try {
      if (batch == null && _bindings.mtmd_encode_chunk(_handle, chunk) != 0) {
        return const ImageDecodeFailed('Image encoding failed.');
      }
      if (cancelled()) {
        return const ImageDecodeFailed('Cancelled after encoding.');
      }
      final output = batch == null
          ? _bindings.mtmd_get_output_embd(_handle)
          : _bindings.mtmd_batch_get_output_embd(batch, chunk);
      if (output == nullptr) {
        return const ImageDecodeFailed('Missing image embeddings.');
      }

      // The helper calls back on the decoding thread after each internal batch.
      return using((arena) {
        final cursor = arena<llama_pos>();
        final callback =
            NativeCallable<
              mtmd_helper_post_decode_callbackFunction
            >.isolateLocal(
              (Pointer<mtmd_helper_embd_batch> batch, Pointer<Void> data) =>
                  cancelled() ? -1 : 0,
              exceptionalReturn: -1,
            );
        arena.onReleaseAll(callback.close);
        final start = request.startPosition!;
        final code = _bindings.mtmd_helper_decode_image_chunk(
          _handle,
          context,
          chunk,
          output,
          start,
          request.sequenceId,
          envelope.maxBatchTokens,
          cursor,
          callback.nativeFunction,
          nullptr,
        );
        if (code != 0) {
          return ImageDecodeFailed('Image decode stopped with code $code.');
        }
        if (cursor.value != start + span.extent.positionCount) {
          return const ImageDecodeFailed(
            'Image decode advanced to an unexpected position.',
          );
        }
        return ImageDecoded(cursor.value);
      });
    } finally {
      if (batch != null) _bindings.mtmd_batch_free(batch);
    }
  }
}
