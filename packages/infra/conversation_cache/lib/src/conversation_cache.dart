import 'dart:async';

import 'package:lru_cache/lru_cache.dart';
import 'package:meta/meta.dart';

/// The newest values of the conversation being looked at, loaded once however
/// many ask and kept warm until the primary moves to another conversation,
/// when the newest of that one are warmed in their place.
abstract class ConversationCache<T> {
  /// Opens in [conversation] and follows [conversations] as the primary
  /// moves, warming the newest keys of each on the way in.
  ConversationCache({
    required String conversation,
    required Stream<String> conversations,
  }) : _conversation = conversation {
    _conversations = conversations.listen(_enter);
    unawaited(_prewarm(conversation));
  }

  /// Values by key, most recently looked at last.
  late final LruCache<String, T> _warm = LruCache(
    capacity: capacity,
    release: release,
  );

  /// Loads in flight by key, shared by everyone asking for one.
  final Map<String, Future<T?>> _loading = {};

  String _conversation;

  late final StreamSubscription<String> _conversations;

  bool _disposed = false;

  /// How many values to keep warm, read afresh each time it matters.
  int get capacity;

  /// The keys worth warming on entering the conversation, newest first.
  List<String> newestKeys();

  /// Loads the value under [key] cold, or null when there is none.
  Future<T?> load(String key);

  /// Lets go of a value no longer held.
  void release(T value) {}

  /// The conversation whose values are addressable.
  String get conversation => _conversation;

  bool get disposed => _disposed;

  /// The value under [key] if it is warm, now the most recently used.
  T? take(String key) => _warm.take(key);

  /// The value under [key], loaded once however many ask and held when it
  /// lands unless this was disposed in the meantime.
  Future<T?> fetch(String key) => _loading.putIfAbsent(key, () => _load(key));

  Future<T?> _load(String key) async {
    final value = await load(key);
    unawaited(_loading.remove(key));
    if (value == null) return null;
    if (_disposed) {
      release(value);
    } else {
      hold(key, value);
    }
    return value;
  }

  /// Holds [value] under [key] as the most recently used, keeping no more
  /// than the capacity.
  void hold(String key, T value) => _warm
    ..capacity = capacity
    ..put(key, value);

  /// Makes [id]'s values the addressable ones, letting the last
  /// conversation's go and warming as many of this one's newest as are kept.
  void _enter(String id) {
    if (_conversation == id) return;
    _conversation = id;
    _warm
      ..clear()
      ..capacity = capacity;
    unawaited(_prewarm(id));
  }

  /// Loads the newest keys oldest first, so the newest ends up the most
  /// recently used, and stops once the conversation moves on.
  Future<void> _prewarm(String conversation) async {
    final newest = newestKeys().take(_warm.capacity).toList();
    for (final key in newest.reversed) {
      if (_disposed || conversation != _conversation) return;
      await fetch(key);
    }
  }

  /// Stops following the primary and lets go of everything warm.
  @mustCallSuper
  Future<void> dispose() async {
    _disposed = true;
    await _conversations.cancel();
    _warm.clear();
  }
}
