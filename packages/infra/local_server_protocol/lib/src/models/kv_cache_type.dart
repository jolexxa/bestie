import 'package:dart_mappable/dart_mappable.dart';

part 'kv_cache_type.mapper.dart';

/// How a model's KV cache stores its keys and values. A smaller element
/// leaves room for more context. Serialized by name.
@MappableEnum()
enum KvCacheType {
  /// Full-precision 16-bit.
  f16,

  /// 8-bit, about half of [f16] with negligible loss.
  q8_0,

  /// 4-bit, about a quarter of [f16] with some loss.
  q4_0,
}
