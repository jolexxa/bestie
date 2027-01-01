import 'dart:async';

import 'package:lru_cache/lru_cache.dart';
import 'package:meta/meta.dart';

/// A cache scoped to one open conversation. Keys identify the exact evidence
/// and readable extent, so a new result never reuses a displaced read.
abstract class ConversationCache<K, T> {
  ConversationCache() {
    unawaited(_prewarm());
  }

  late final LruCache<K, T> _warm = LruCache(
    capacity: capacity,
    release: release,
  );

  final Map<K, Future<T?>> _loading = {};
  bool _disposed = false;

  int get capacity;
  Iterable<K> newestKeys();
  Future<T?> load(K key);
  void release(T value) {}
  bool authorized(K key);
  bool get disposed => _disposed;

  bool current(K key) => !_disposed && authorized(key);

  T? take(K key) => current(key) ? _warm.take(key) : null;

  /// Concurrent reads of the same evidence share one load.
  Future<T?> fetch(K key) {
    if (!current(key)) return Future.value();
    return _loading.putIfAbsent(key, () => _load(key));
  }

  Future<T?> _load(K key) async {
    try {
      final value = await load(key);
      if (value == null || !hold(key, value)) return null;
      return value;
    } finally {
      unawaited(_loading.remove(key));
    }
  }

  bool hold(K key, T value) {
    if (!current(key)) {
      release(value);
      return false;
    }
    _warm
      ..capacity = capacity
      ..put(key, value);
    return true;
  }

  Future<void> _prewarm() async {
    final newest = newestKeys().take(capacity).toList();
    for (final key in newest.reversed) {
      if (_disposed) return;
      await fetch(key);
    }
  }

  @mustCallSuper
  Future<void> dispose() async {
    _disposed = true;
    _warm.clear();
  }
}
