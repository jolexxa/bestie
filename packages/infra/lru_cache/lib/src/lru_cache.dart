/// Keeps the [capacity] most recently used values, letting go of the rest
/// oldest first.
///
/// A pinned value is never let go of, so more may be held while pins hold
/// them there.
final class LruCache<K, V> {
  LruCache({required int capacity, void Function(V value)? release})
    : _capacity = capacity,
      _release = release ?? _keep;

  final void Function(V value) _release;

  /// Unpinned values, least recently used first.
  final Map<K, V> _held = {};

  /// Pinned values, by how many pins hold each.
  final Map<K, _Pinned<V>> _pinned = {};

  int _capacity;

  /// How many values may be held. Setting it refits.
  int get capacity => _capacity;
  set capacity(int value) {
    _capacity = value;
    fit();
  }

  int get length => _held.length + _pinned.length;

  bool contains(K key) => _held.containsKey(key) || _pinned.containsKey(key);

  /// The value under [key], now the most recently used, or null.
  V? take(K key) {
    if (_held.containsKey(key)) {
      final value = _held.remove(key) as V;
      return _held[key] = value;
    }
    return _pinned[key]?.value;
  }

  /// Holds [value] under [key] as the most recently used, replacing and
  /// releasing what was there. [pinned] holds it with a pin from the start,
  /// on top of any the key already had.
  void put(K key, V value, {bool pinned = false}) {
    final pins = _let(key, value) + (pinned ? 1 : 0);
    if (pins > 0) {
      _pinned[key] = _Pinned(value, pins);
    } else {
      _held[key] = value;
    }
    fit();
  }

  /// Keeps the value under [key] until as many [unpin]s follow. Pinning what
  /// is not held does nothing.
  void pin(K key) {
    final pinned = _pinned[key];
    if (pinned != null) {
      pinned.pins++;
      return;
    }
    if (!_held.containsKey(key)) return;
    _pinned[key] = _Pinned(_held.remove(key) as V, 1);
  }

  void unpin(K key) {
    final pinned = _pinned[key];
    if (pinned == null) return;
    pinned.pins--;
    if (pinned.pins > 0) return;
    _pinned.remove(key);
    _held[key] = pinned.value;
    fit();
  }

  /// Lets go of unpinned values, oldest first, until no more than the
  /// capacity are held.
  void fit() {
    while (length > _capacity && _held.isNotEmpty) {
      _release(_held.remove(_held.keys.first) as V);
    }
  }

  /// Lets go of everything, pinned or not.
  void clear() {
    final values = [
      ..._held.values,
      for (final pinned in _pinned.values) pinned.value,
    ];
    _held.clear();
    _pinned.clear();
    values.forEach(_release);
  }

  /// Drops what [key] held before [value], releasing it unless it is [value],
  /// and answers how many pins it had.
  int _let(K key, V value) {
    final V previous;
    final int pins;
    if (_held.containsKey(key)) {
      previous = _held.remove(key) as V;
      pins = 0;
    } else if (_pinned.containsKey(key)) {
      final pinned = _pinned.remove(key)!;
      previous = pinned.value;
      pins = pinned.pins;
    } else {
      return 0;
    }
    if (!identical(previous, value)) _release(previous);
    return pins;
  }

  static void _keep(Object? value) {}
}

final class _Pinned<V> {
  _Pinned(this.value, this.pins);

  final V value;
  int pins;
}
