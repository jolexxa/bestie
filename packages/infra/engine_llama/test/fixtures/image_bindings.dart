// Match the native API names.
// ignore_for_file: non_constant_identifier_names
import 'dart:ffi';
import 'dart:typed_data';

import 'package:engine_llama/src/native/llama_projector.dart';
import 'package:engine_llama/src/native/models/models.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:ffi/ffi.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';

import 'fake_mtmd_bindings.dart';

final image = PromptImage(Uint8List.fromList([0xff, 0xd8, 0xff]));

final class ImageBindings extends FakeMtmdBindings {
  final arena = Arena();
  int width = 100;
  int height = 100;
  String? fail;
  int bitmapsFreed = 0;
  int chunksFreed = 0;
  int decoded = 0;
  bool externalFallback = false;
  bool? bos;

  int batchesFreed = 0;
  @override
  Pointer<mtmd_batch> mtmd_batch_init(Pointer<mtmd_context> ctx) =>
      fail == 'allocate' ? nullptr : Pointer.fromAddress(99);
  @override
  int mtmd_batch_add_chunk(
    Pointer<mtmd_batch> batch,
    Pointer<mtmd_input_chunk> chunk,
  ) => fail == 'add' ? 1 : 0;
  @override
  Pointer<Float> mtmd_batch_get_output_embd(
    Pointer<mtmd_batch> batch,
    Pointer<mtmd_input_chunk> chunk,
  ) => Pointer.fromAddress(1);
  @override
  void mtmd_batch_free(Pointer<mtmd_batch> batch) {
    batchesFreed++;
  }

  LlamaProjector open({Future<int> Function(int)? encodeBatch}) =>
      (LlamaProjector.open(
                this,
                LlamaModelHandle(pointer: nullptr, vocab: nullptr),
                const ProjectorOptions(path: 'proj', threads: 2),
                encodeBatch: encodeBatch,
              )
              as ProjectorOpened)
          .projector;

  @override
  mtmd_helper_init_opt mtmd_helper_init_opt_default() =>
      Struct.create<mtmd_helper_init_opt>();
  @override
  int mtmd_helper_get_media_meta(
    Pointer<UnsignedChar> buf,
    int len,
    mtmd_helper_init_opt opt,
    Pointer<mtmd_helper_media_meta> meta,
  ) {
    externalFallback = opt.video_params.decoder == nullptr;
    meta.ref
      ..typeAsInt = mtmd_helper_media_type.MTMD_HELPER_MEDIA_TYPE_IMAGE.value
      ..width = width
      ..height = height;
    return fail == 'header' ? 1 : 0;
  }

  @override
  mtmd_helper_bitmap_wrapper mtmd_helper_bitmap_init_from_buf(
    Pointer<mtmd_context> ctx,
    Pointer<UnsignedChar> buf,
    int len,
    bool placeholder,
    mtmd_helper_init_opt opt,
  ) {
    decoded++;
    externalFallback |= opt.video_params.decoder == nullptr;
    return Struct.create<mtmd_helper_bitmap_wrapper>()
      ..bitmap = fail == 'bitmap' ? nullptr : Pointer.fromAddress(1);
  }

  @override
  void mtmd_bitmap_free(Pointer<mtmd_bitmap> p) {
    bitmapsFreed++;
  }

  @override
  Pointer<mtmd_input_chunks> mtmd_input_chunks_init() =>
      fail == 'allocate' ? nullptr : Pointer.fromAddress(2);
  @override
  void mtmd_input_chunks_free(Pointer<mtmd_input_chunks> p) {
    chunksFreed++;
  }

  @override
  int mtmd_tokenize_from_parts(
    Pointer<mtmd_context> ctx,
    Pointer<mtmd_input_chunks> chunks,
    Pointer<Pointer<mtmd_input_part>> parts,
    int count,
    bool special,
  ) {
    bos = special;
    return fail == 'tokenize' ? 1 : 0;
  }

  @override
  int mtmd_input_chunks_size(Pointer<mtmd_input_chunks> chunks) =>
      fail == 'suffix' ? 2 : 3;
  @override
  Pointer<mtmd_input_chunk> mtmd_input_chunks_get(
    Pointer<mtmd_input_chunks> chunks,
    int i,
  ) => fail == 'chunk' ? nullptr : Pointer.fromAddress(i + 1);
  @override
  mtmd_input_chunk_type mtmd_input_chunk_get_type(
    Pointer<mtmd_input_chunk> chunk,
  ) => fail == 'count'
      ? mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_COUNT
      : fail == 'audio'
      ? mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_AUDIO
      : chunk.address == 2
      ? mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_IMAGE
      : mtmd_input_chunk_type.MTMD_INPUT_CHUNK_TYPE_TEXT;
  @override
  Pointer<llama_token> mtmd_input_chunk_get_tokens_text(
    Pointer<mtmd_input_chunk> chunk,
    Pointer<Size> length,
  ) {
    length.value = 1;
    return fail == 'text'
        ? nullptr
        : (arena<llama_token>()..value = chunk.address);
  }

  @override
  Pointer<Char> mtmd_input_chunk_get_id(Pointer<mtmd_input_chunk> chunk) =>
      fail == 'id' ? nullptr : 'digest'.toNativeUtf8(allocator: arena).cast();
  @override
  int mtmd_input_chunk_get_n_tokens(Pointer<mtmd_input_chunk> chunk) => 2040;
  @override
  int mtmd_input_chunk_get_n_pos(Pointer<mtmd_input_chunk> chunk) => 60;

  int encodes = 0;
  int batches = 0;
  int? batchLimit;
  void Function()? afterEncode;
  void Function()? afterBatch;

  @override
  bool mtmd_decode_use_non_causal(
    Pointer<mtmd_context> ctx,
    Pointer<mtmd_input_chunk> chunk,
  ) => fail == 'noncausal';
  @override
  int mtmd_encode_chunk(
    Pointer<mtmd_context> ctx,
    Pointer<mtmd_input_chunk> chunk,
  ) {
    encodes++;
    afterEncode?.call();
    return fail == 'encode' ? -1 : 0;
  }

  @override
  Pointer<Float> mtmd_get_output_embd(Pointer<mtmd_context> ctx) =>
      fail == 'output' ? nullptr : Pointer.fromAddress(1);
  @override
  int mtmd_helper_decode_image_chunk(
    Pointer<mtmd_context> ctx,
    Pointer<llama_context> lctx,
    Pointer<mtmd_input_chunk> chunk,
    Pointer<Float> encoded,
    int start,
    int seq,
    int limit,
    Pointer<llama_pos> cursor,
    mtmd_helper_post_decode_callback callback,
    Pointer<Void> data,
  ) {
    batchLimit = limit;
    for (var offset = 0; offset < 2040; offset += limit) {
      batches++;
      afterBatch?.call();
      final code =
          callback.asFunction<Dartmtmd_helper_post_decode_callbackFunction>()(
            nullptr,
            data,
          );
      if (code != 0) return code;
    }
    cursor.value = start + (fail == 'cursor' ? 2040 : 60);
    return 0;
  }
}
