import 'package:config_protocol/src/config_key.dart';

/// A JSON object used as a keyed configuration collection.
typedef ConfigMap = Map<String, Object?>;

/// The typed address of a map or one of its entries.
typedef ConfigMapAddress = ConfigAddress<ConfigMap>;

/// Deep-copies a JSON-compatible configuration map.
ConfigMap copyConfigMap(ConfigMap source) => <String, Object?>{
  for (final entry in source.entries)
    if (entry.value != null) entry.key: _copyConfigValue(entry.value),
};

Object? _copyConfigValue(Object? value) => switch (value) {
  ConfigMap() => copyConfigMap(value),
  Map() => copyConfigMap(value.cast<String, Object?>()),
  List() => [for (final item in value) _copyConfigValue(item)],
  _ => value,
};

/// Compares JSON-compatible maps structurally, including nested collections.
bool configMapsEqual(ConfigMap? left, ConfigMap? right) {
  if (identical(left, right)) return true;
  if (left == null || right == null || left.length != right.length) {
    return false;
  }
  for (final entry in left.entries) {
    if (!right.containsKey(entry.key) ||
        !_configValuesEqual(entry.value, right[entry.key])) {
      return false;
    }
  }
  return true;
}

bool _configValuesEqual(Object? left, Object? right) {
  if (left is Map && right is Map) {
    return configMapsEqual(
      left.cast<String, Object?>(),
      right.cast<String, Object?>(),
    );
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!_configValuesEqual(left[index], right[index])) return false;
    }
    return true;
  }
  return left == right;
}
