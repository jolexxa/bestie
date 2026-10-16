/// Keeps the [capacity] most recently used values, letting go of the rest
/// oldest first.
final class LruCache<K, V> {
  LruCache({required int capacity, void Function(V value)? release})
    : _capacity = capacity,
      _release = release ?? _keep;

  final void Function(V value) _release;

  /// Values, least recently used first.
  final Map<K, V> _values = {};

  int _capacity;

  /// How many values may be held. Setting it refits.
  int get capacity => _capacity;
  set capacity(int value) {
    _capacity = value;
    fit();
  }

  int get length => _values.length;

  bool contains(K key) => _values.containsKey(key);

  /// The value under [key], now the most recently used, or null.
  V? take(K key) {
    if (!_values.containsKey(key)) return null;
    final value = _values.remove(key) as V;
    return _values[key] = value;
  }

  /// Holds [value] under [key] as the most recently used, replacing and
  /// releasing what was there.
  void put(K key, V value) {
    if (_values.containsKey(key)) {
      final previous = _values.remove(key) as V;
      if (!identical(previous, value)) _release(previous);
    }
    _values[key] = value;
    fit();
  }

  /// Lets go of values, oldest first, until no more than the capacity are
  /// held.
  void fit() => _letGoPast(_capacity);

  /// Lets go of everything.
  void clear() => _letGoPast(0);

  void _letGoPast(int count) {
    while (_values.length > count) {
      _release(_values.remove(_values.keys.first) as V);
    }
  }

  static void _keep(Object? value) {}
}
