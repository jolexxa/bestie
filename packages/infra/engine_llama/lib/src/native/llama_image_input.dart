part of 'llama_projector.dart';

/// All headers are checked against one turn's budget before decoding pixels.
final class _ImageInput {
  _ImageInput(this.projector, this.arena);

  final LlamaProjector projector;
  final Arena arena;
  LlamaCppBindings get api => projector._bindings;
  // A null decoder would let malformed images fall through to ffprobe.
  late final options = api.mtmd_helper_init_opt_default()
    ..video_params.decoder = arena<mtmd_helper_video_decoder>();

  PreparePromptResult prepare(List<PromptPart> parts, bool addBos) {
    var bytesLeft = 16 * 1024 * 1024;
    var pixelsLeft = 16 * 1024 * 1024;
    final buffers = <int, Pointer<UnsignedChar>>{};
    final meta = arena<mtmd_helper_media_meta>();
    for (var i = 0; i < parts.length; i++) {
      if (parts[i] case PromptImage(:final bytes)) {
        bytesLeft -= bytes.length;
        if (bytesLeft < 0 || buffers.length >= 8) {
          return const PromptPreparationFailed(
            'At most eight images and 16 MiB per prompt.',
          );
        }
        if (!_supported(bytes)) {
          return const PromptPreparationFailed('Expected a PNG or JPEG.');
        }
        final buffer = arena<Uint8>(bytes.length);
        buffer.asTypedList(bytes.length).setAll(0, bytes);
        buffers[i] = buffer.cast();
        if (api.mtmd_helper_get_media_meta(
                  buffer.cast(),
                  bytes.length,
                  options,
                  meta,
                ) !=
                0 ||
            meta.ref.type !=
                mtmd_helper_media_type.MTMD_HELPER_MEDIA_TYPE_IMAGE) {
          return const PromptPreparationFailed('Unreadable image header.');
        }
        final width = meta.ref.width;
        final height = meta.ref.height;
        pixelsLeft -= width * height;
        if (width < 1 ||
            height < 1 ||
            width > 8192 ||
            height > 8192 ||
            pixelsLeft < 0) {
          return const PromptPreparationFailed(
            'Image dimensions exceed the prompt budget.',
          );
        }
      }
    }

    final input = arena<Pointer<mtmd_input_part>>(parts.length);
    for (var i = 0; i < parts.length; i++) {
      final part = arena<mtmd_input_part>();
      input[i] = part;
      switch (parts[i]) {
        case PromptText(:final text):
          final value = text.toNativeUtf8(allocator: arena);
          final content = arena<mtmd_input_text>();
          content.ref
            ..text = value.cast()
            ..text_len = value.length
            ..parse_special = true;
          part.ref.text = content;
        case PromptImage(:final bytes):
          final bitmap = api
              .mtmd_helper_bitmap_init_from_buf(
                projector._handle,
                buffers[i]!,
                bytes.length,
                false,
                options,
              )
              .bitmap;
          if (bitmap == nullptr) {
            return const PromptPreparationFailed('Could not decode the image.');
          }
          arena.onReleaseAll(() => api.mtmd_bitmap_free(bitmap));
          part.ref.bitmap = bitmap;
      }
    }
    final chunks = api.mtmd_input_chunks_init();
    if (chunks == nullptr) {
      return const PromptPreparationFailed('Could not allocate image chunks.');
    }
    final resources = _LlamaEmbeddings(projector, chunks);
    var transferred = false;
    try {
      if (api.mtmd_tokenize_from_parts(
            projector._handle,
            chunks,
            input,
            parts.length,
            addBos,
          ) !=
          0) {
        return const PromptPreparationFailed('Image tokenization failed.');
      }
      final prompt = _read(resources);
      if (prompt == null || !prompt.valid || prompt.embeddings.isEmpty) {
        return const PromptPreparationFailed(
          'Invalid image chunks or missing final text token.',
        );
      }
      transferred = true;
      return PromptPrepared(prompt, resources: resources);
    } finally {
      if (!transferred) resources.dispose();
    }
  }

  bool _supported(Uint8List bytes) => switch (bytes) {
    [0xff, 0xd8, 0xff, ...] || [137, 80, 78, 71, 13, 10, 26, 10, ...] => true,
    _ => false,
  };

  PreparedPrompt? _read(_LlamaEmbeddings resources) {
    final tokens = <int>[];
    var offset = 0;
    final length = arena<Size>();
    final count = api.mtmd_input_chunks_size(resources.chunks);
    for (var i = 0; i < count; i++) {
      final chunk = api.mtmd_input_chunks_get(resources.chunks, i);
      if (chunk == nullptr) return null;
      switch (api.mtmd_input_chunk_get_type(chunk)) {
        case mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_TEXT:
          final ptr = api.mtmd_input_chunk_get_tokens_text(chunk, length);
          if (ptr == nullptr && length.value != 0) return null;
          if (length.value > 0) tokens.addAll(ptr.asTypedList(length.value));
          offset += length.value;
        case mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_IMAGE:
          final id = api.mtmd_input_chunk_get_id(chunk);
          if (id == nullptr || id[0] == 0) return null;
          final span = EmbeddingSpan(
            start: offset,
            fingerprint:
                '${id.cast<Utf8>().toDartString()}:${resources.spans.length}',
            encoderId: projector._encoderId,
            extent: PromptExtent(
              tokenCount: api.mtmd_input_chunk_get_n_tokens(chunk),
              positionCount: api.mtmd_input_chunk_get_n_pos(chunk),
            ),
          );
          resources.spans[offset] = span;
          resources.images[offset] = chunk;
          offset = span.end;
        case mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_AUDIO:
        case mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_COUNT:
          return null;
      }
    }
    return PreparedPrompt(
      Int64List.fromList(tokens),
      List.unmodifiable(resources.spans.values),
    );
  }
}

final class _LlamaEmbeddings implements PreparedEmbeddings {
  _LlamaEmbeddings(this.owner, this.chunks);
  final LlamaProjector owner;
  final Pointer<mtmd_input_chunks> chunks;
  final spans = <int, EmbeddingSpan>{};
  final images = <int, Pointer<mtmd_input_chunk>>{};
  bool disposed = false;

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    owner._bindings.mtmd_input_chunks_free(chunks);
  }
}
