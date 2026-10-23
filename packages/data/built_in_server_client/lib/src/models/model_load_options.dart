import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

part 'model_load_options.mapper.dart';

/// How the built-in server is asked to load every model, as configured.
@model
@MappableClass()
final class ModelLoadOptions with ModelLoadOptionsMappable {
  const ModelLoadOptions({required this.kvCacheType, this.contextCap});

  /// What models load with until the client is configured: as much context
  /// as fits, the KV cache at q8_0.
  static const defaults = ModelLoadOptions(kvCacheType: KvCacheType.q8_0);

  /// The most context to run a model with; null for as much as fits.
  final int? contextCap;

  /// How the KV cache stores what it holds.
  final KvCacheType kvCacheType;

  @override
  String toString() =>
      'ModelLoadOptions(contextCap: $contextCap, kvCacheType: '
      '${kvCacheType.name})';
}
