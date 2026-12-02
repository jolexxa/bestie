import 'package:config_protocol/src/config_codec.dart';
import 'package:config_protocol/src/config_effect.dart';
import 'package:config_protocol/src/config_field.dart';
import 'package:config_protocol/src/config_key.dart';
import 'package:config_protocol/src/config_map.dart';
import 'package:config_protocol/src/config_path.dart';

/// A map collection whose entries have independent typed addresses.
final class ConfigMapCollection {
  ConfigMapCollection({
    required String id,
    required ConfigPath path,
    ConfigScope? scope,
    String label = 'Entries',
    String description = 'A keyed collection.',
  }) : scope = scope ?? ConfigScope.global,
       key = ConfigKey<ConfigMap>(
         id: id,
         path: List.unmodifiable(path),
         codec: ConfigCodecs.maps,
         defaultValue: () => <String, Object?>{},
         field: MapField(label: label, description: description),
         effect: ConfigEffect.onCommit,
       ),
       entryKey = ConfigKey<ConfigMap>(
         id: '$id.entry',
         path: const [],
         codec: ConfigCodecs.maps,
         defaultValue: () => <String, Object?>{},
         field: MapField(label: label, description: description),
         effect: ConfigEffect.onCommit,
       );

  final ConfigKey<ConfigMap> key;
  final ConfigKey<ConfigMap> entryKey;
  final ConfigScope scope;

  /// The whole persisted collection.
  ConfigMapAddress get address => key.at(scope);

  /// One independently editable entry.
  ConfigMapAddress entry(String id) => entryKey.at(scopeOf(id));

  /// The scope used by ordinary scalar keys within one entry.
  ConfigScope scopeOf(String id) =>
      ConfigScope.path([...scope.path, ...key.path, id]);

  /// [path] relative to this collection, or null when it lies outside it.
  ConfigPath? relativePathOf(ConfigPath path) {
    final base = address.path;
    if (path.length <= base.length) return null;
    for (var index = 0; index < base.length; index++) {
      if (path[index] != base[index]) return null;
    }
    return path.sublist(base.length);
  }
}
