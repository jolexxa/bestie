import 'package:command_protocol/command_protocol.dart';
import 'package:config_protocol/src/config_key.dart';
import 'package:config_protocol/src/config_map.dart';

/// Feature-owned operations on one collection. Drafts are local to the editor.
abstract interface class ConfigCollectionEditor {
  String get collectionId;
  ConfigCollectionRoster get roster;
  Stream<ConfigCollectionRoster> get rosterStream;

  ConfigEntryDraft createDraft({String? presetId});
  ConfigEntryDraft? loadDraft(String id);
  ConfigSaveResult saveDraft(ConfigEntryDraft draft);
  ConfigDeleteResult deleteEntry(String id);
}

/// A snapshot safe to display before opening an entry.
abstract interface class ConfigCollectionRoster {
  List<ConfigCollectionEntry> get entries;
  ConfigCollectionEntry? entry(String id);
  String? deletionWarning(String id);
}

abstract interface class ConfigCollectionEntry {
  String get id;
  String get displayName;
  String get subtitle;
  bool get editable;
  ConfigEntryCommand? get command;
}

final class ConfigEntryCommand {
  const ConfigEntryCommand(this.label, this.description, this.request);

  final String label;
  final String description;
  final CommandOpenRequest request;
}

/// Values are keyed by field identity. Only the selected draft holds secrets.
final class ConfigEntryDraft {
  ConfigEntryDraft({
    this.id,
    this.presetId,
    Map<ConfigKeyBase, Object?> values = const {},
  }) : _values = copyConfigMap({
         for (final entry in values.entries)
           entry.key.id: entry.key.encode(entry.value),
       });

  ConfigEntryDraft._(this.id, this.presetId, this._values);

  final String? id;
  final String? presetId;
  final ConfigMap _values;

  Object? value(ConfigKeyBase key) =>
      key.decode(copyConfigMap(_values)[key.id]) ?? key.defaultObjectValue();

  T read<T>(ConfigKey<T> key) => value(key) as T;

  ConfigEntryDraft withValue(ConfigKeyBase key, Object? value) =>
      ConfigEntryDraft._(
        id,
        presetId,
        copyConfigMap({..._values, key.id: key.encode(value)}),
      );

  ConfigEntryDraft only(Iterable<ConfigKeyBase> keys) =>
      ConfigEntryDraft._(id, presetId, {
        for (final key in keys)
          if (_values.containsKey(key.id)) key.id: _values[key.id],
      });

  bool hasSameValues(ConfigEntryDraft other) =>
      configMapsEqual(_values, other._values);
}

sealed class ConfigSaveResult {
  const ConfigSaveResult();
}

sealed class ConfigDeleteResult {
  const ConfigDeleteResult();
}

final class ConfigEntrySaved extends ConfigSaveResult {
  const ConfigEntrySaved(this.id);
  final String id;
}

final class ConfigEntryDeleted extends ConfigDeleteResult {
  const ConfigEntryDeleted();
}

final class ConfigEntryInvalid extends ConfigSaveResult {
  const ConfigEntryInvalid(this.message, {this.field});
  final String message;
  final ConfigKeyBase? field;
}

final class ConfigEntryMissing implements ConfigSaveResult, ConfigDeleteResult {
  const ConfigEntryMissing();
}

final class ConfigEntryWriteFailed
    implements ConfigSaveResult, ConfigDeleteResult {
  const ConfigEntryWriteFailed(this.message);
  final String message;
}
