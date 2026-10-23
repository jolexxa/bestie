import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';

const _kvCacheTypeCodec = ConfigCodec<KvCacheType>(
  decode: _decodeKvCacheType,
  encode: _encodeKvCacheType,
);

KvCacheType? _decodeKvCacheType(Object? raw) =>
    raw is String ? KvCacheType.values.asNameMap()[raw] : null;

Object? _encodeKvCacheType(KvCacheType? type) => type?.name;

/// How the built-in server loads models, kept under `provider.local`.
@model
final class BuiltInServerConfigKeys {
  const BuiltInServerConfigKeys({
    required this.contextCap,
    required this.kvCacheType,
  });

  factory BuiltInServerConfigKeys.defaults() => BuiltInServerConfigKeys(
    contextCap: ConfigKey<int>(
      id: 'provider.local.context_cap',
      path: const ['provider', 'local', 'contextCap'],
      codec: ConfigCodecs.integers,
      defaultValue: () => 0,
      field: const NumericField(
        label: 'Context cap',
        description:
            'The most context a local model may run with. 0 = as much as '
            'fits in memory. Applies on reconnect.',
        min: 0,
        max: 2097152,
        step: 1024,
      ),
      effect: ConfigEffect.onCommit,
    ),
    kvCacheType: ConfigKey<KvCacheType>(
      id: 'provider.local.kv_cache_type',
      path: const ['provider', 'local', 'kvCacheType'],
      codec: _kvCacheTypeCodec,
      defaultValue: () => KvCacheType.q8_0,
      field: EnumField(
        label: 'KV cache type',
        description:
            'Quantize the KV cache to fit more context. q8_0 halves it with '
            'negligible loss; q4_0 quarters it with some loss. Applies on '
            'reconnect.',
        options: () => KvCacheType.values,
        optionLabel: (type) => type.name,
      ),
      effect: ConfigEffect.onCommit,
    ),
  );

  /// The most context a model may run with; 0 for as much as fits.
  final ConfigKey<int> contextCap;

  /// How the KV cache stores what it holds.
  final ConfigKey<KvCacheType> kvCacheType;

  /// Keys the load options are built from.
  Iterable<ConfigKeyBase> get optionsKeys => [contextCap, kvCacheType];
}
