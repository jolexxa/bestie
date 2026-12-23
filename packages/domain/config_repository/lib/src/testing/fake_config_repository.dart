import 'dart:async';

import 'package:bestie_config/bestie_config.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:config_repository/src/config_key_resolver.dart';
import 'package:config_repository/src/config_notifications.dart';
import 'package:config_repository/src/config_repository.dart';
import 'package:meta/meta.dart';

/// A [ConfigRepository] backed by a plain map, for testing the consumers that
/// resolve and subscribe to configuration. Values are kept per address and
/// read the way the real repository reads them: along the key's resolution
/// chain, then a scope default, then the key's own default.
final class FakeConfigRepository implements ConfigRepository {
  FakeConfigRepository([Map<String, Object?> values = const {}])
    : _values = {
        for (final entry in values.entries)
          _Slot.global(entry.key): entry.value,
      };

  final Map<_Slot, Object?> _values;
  final Map<_Slot, ConfigAddressBase> _addresses = {};
  final Map<_Slot, Object?> _scopeDefaults = {};
  final _notifications = ConfigNotifications();

  @override
  Stream<ConfigChange> get changes => _notifications.queued;

  @override
  Stream<ConfigChange> get immediateChanges => _notifications.immediate;

  /// The value set for [keyId] at the global scope, or null when it falls
  /// through to the key's own default.
  Object? operator [](String keyId) => _values[_Slot.global(keyId)];

  ConfigAddressBase _setGlobal(String keyId, Object? value) {
    final slot = _Slot.global(keyId);
    _values[slot] = value;
    return _addresses.putIfAbsent(
      slot,
      () => ConfigKey<Object?>(
        id: keyId,
        path: keyId.split('.'),
        codec: const ConfigCodec(decode: _identity, encode: _identity),
        defaultValue: () => null,
        field: MapField(label: keyId, description: keyId),
      ).global,
    );
  }

  static Object? _identity(Object? value) => value;

  /// Sets [keyId] to [value] at the global scope and announces it, the way a
  /// commit would, so a subscriber re-resolves.
  void operator []=(String keyId, Object? value) {
    _announce(ConfigChange([_setGlobal(keyId, value)]));
  }

  /// Sets several global values and announces them as one change.
  void setAll(Map<String, Object?> values) {
    _announce(
      ConfigChange([
        for (final entry in values.entries) _setGlobal(entry.key, entry.value),
      ]),
    );
  }

  /// Announces [keyIds] as changed without altering any value.
  void announce(Set<String> keyIds) =>
      _announce(ConfigChange.ids(keyIds: keyIds));

  /// Sets [value] at [address], whatever its scope, and announces it.
  void set(ConfigAddressBase address, Object? value) => seed({address: value});

  /// Sets several values at their addresses and announces them as one change.
  void seed(Map<ConfigAddressBase, Object?> values) {
    for (final entry in values.entries) {
      _addresses[_Slot.of(entry.key)] = entry.key;
      _values[_Slot.of(entry.key)] = entry.value;
    }
    _announce(ConfigChange(values.keys));
  }

  @override
  void applyScopeDefaults(Map<ConfigAddressBase, Object?> defaults) {
    _scopeDefaults
      ..clear()
      ..addEntries(
        defaults.entries.map(
          (entry) => MapEntry(_Slot.of(entry.key), entry.value),
        ),
      );
    _announce(ConfigChange(defaults.keys));
  }

  @override
  Resolved<Object?> inspectBase(ConfigAddressBase address) {
    for (final candidate in address.key.resolution.chainBase(address)) {
      final read = _read(candidate);
      if (read != null) return read;
    }
    return Resolved<Object?>(
      value: address.key.defaultObjectValue(),
      source: null,
    );
  }

  @override
  Resolved<T> inspect<T>(ConfigAddress<T> address) {
    final resolved = inspectBase(address);
    return Resolved<T>(value: resolved.value as T, source: resolved.source);
  }

  Resolved<Object?>? _read(ConfigAddressBase address) {
    final slot = _Slot.of(address);
    if (_values.containsKey(slot)) {
      return Resolved<Object?>(value: _values[slot], source: address);
    }
    if (_scopeDefaults.containsKey(slot)) {
      return Resolved<Object?>(value: _scopeDefaults[slot], source: address);
    }
    return null;
  }

  @override
  Object? resolveBase(ConfigAddressBase address) => inspectBase(address).value;

  @override
  T resolve<T>(ConfigAddress<T> address) => inspect(address).value;

  @override
  bool isExplicitBase(ConfigAddressBase address) =>
      _values.containsKey(_Slot.of(address));

  @override
  bool isExplicit<T>(ConfigAddress<T> address) => isExplicitBase(address);

  @override
  bool definesBase(ConfigAddressBase address) =>
      isExplicitBase(address) || _scopeDefaults.containsKey(_Slot.of(address));

  @override
  bool defines<T>(ConfigAddress<T> address) => definesBase(address);

  @override
  ConfigView view({ConfigEdits edits = const {}}) {
    if (edits.isEmpty) return this;
    final preview = FakeConfigRepository();
    preview._values.addAll(_values);
    preview._addresses.addAll(_addresses);
    preview._scopeDefaults.addAll(_scopeDefaults);
    preview._applyEdits(edits);
    return preview;
  }

  @override
  ConfigMap readMap(ConfigMapCollection collection) {
    final overlay = ConfigLayer();
    for (final MapEntry(key: slot, :value) in _values.entries) {
      final address = _addresses[slot];
      if (address == null) continue;
      final path = collection.relativePathOf(address.path);
      if (path == null) continue;
      overlay.write(path, address.key.encode(value));
    }
    return copyConfigMap(overlay.toMap());
  }

  @override
  Stream<ConfigMap> watchMap(ConfigMapCollection collection) =>
      Stream<ConfigMap>.multi((listener) {
        var last = readMap(collection);
        listener.add(last);
        final sub = changes.listen((_) {
          final next = readMap(collection);
          if (configMapsEqual(last, next)) return;
          last = next;
          listener.add(next);
        }, onDone: listener.close);
        listener.onCancel = sub.cancel;
      });

  @override
  void applyLive(ConfigEdits edits) => _applyEdits(edits);

  /// Simulate a rejected write without updating subscribers or saved values.
  ConfigCommitFailed? commitFailure;

  @override
  ConfigCommitResult commit(ConfigEdits edits) {
    if (commitFailure case final failure?) return failure;
    _applyEdits(edits);
    return const ConfigCommitted();
  }

  @override
  Stream<T> watch<T>(ConfigAddress<T> address) => Stream<T>.multi((listener) {
    var last = inspect(address).value;
    listener.add(last);
    final sub = changes.listen(
      (_) {
        final next = inspect(address).value;
        if (next == last) return;
        last = next;
        listener.add(next);
      },
      onDone: listener.close,
    );
    listener.onCancel = sub.cancel;
  });

  @override
  Future<void> dispose() => _notifications.close();

  void _applyEdits(ConfigEdits edits) {
    if (edits.isEmpty) return;
    for (final entry in edits.entries) {
      final slot = _Slot.of(entry.key);
      if (entry.value case SetConfigValue(:final value)) {
        _addresses[slot] = entry.key;
        _values[slot] = value;
      } else {
        final removed = _addresses.entries
            .where(
              (candidate) =>
                  candidate.key == slot ||
                  entry.key.key.field is MapField &&
                      _isWithin(candidate.value.path, entry.key.path),
            )
            .map((candidate) => candidate.key)
            .toList();
        for (final removedSlot in removed) {
          _addresses.remove(removedSlot);
          _values.remove(removedSlot);
        }
        _addresses.remove(slot);
        _values.remove(slot);
      }
    }
    _announce(ConfigChange(edits.keys));
  }

  static bool _isWithin(ConfigPath path, ConfigPath parent) {
    if (path.length <= parent.length) return false;
    for (var index = 0; index < parent.length; index++) {
      if (path[index] != parent[index]) return false;
    }
    return true;
  }

  void _announce(ConfigChange change) => _notifications.add(change);
}

/// One stored value: a key at a scope, compared by value so that addresses
/// built from different key instances still meet.
@immutable
final class _Slot {
  _Slot.of(ConfigAddressBase address)
    : keyId = address.key.id,
      scope = address.scope;

  _Slot.global(this.keyId) : scope = ConfigScope.global;

  final String keyId;
  final ConfigScope scope;

  @override
  bool operator ==(Object other) =>
      other is _Slot && other.keyId == keyId && other.scope == scope;

  @override
  int get hashCode => Object.hash(keyId, scope);
}
