import 'package:dart_mappable/dart_mappable.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';

part 'llama_pooling_type.mapper.dart';

/// How an embedding context pools token states into one vector per sequence.
@MappableEnum()
enum LlamaPoolingType {
  /// No pooling: one embedding per token, no per-sequence vector.
  none,

  /// The average of every token state.
  mean,

  /// The first token's state.
  cls,

  /// The last token's state.
  last,

  /// A reranking score instead of a vector.
  rank;

  /// The native pooling type.
  llama_pooling_type get native => switch (this) {
    LlamaPoolingType.none => llama_pooling_type.LLAMA_POOLING_TYPE_NONE,
    LlamaPoolingType.mean => llama_pooling_type.LLAMA_POOLING_TYPE_MEAN,
    LlamaPoolingType.cls => llama_pooling_type.LLAMA_POOLING_TYPE_CLS,
    LlamaPoolingType.last => llama_pooling_type.LLAMA_POOLING_TYPE_LAST,
    LlamaPoolingType.rank => llama_pooling_type.LLAMA_POOLING_TYPE_RANK,
  };
}
