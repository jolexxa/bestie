import 'dart:async';

import 'package:conversation_cache/conversation_cache.dart';
import 'package:test/test.dart';

/// A cache of strings whose loads a test answers by hand.
final class _Strings extends ConversationCache<String, String> {
  _Strings({
    required this.onDisk,
    this.newest = const [],
    this.capacity = 2,
  });

  /// What a load finds, by key.
  final Map<String, String> onDisk;

  /// Loads held open until the test completes them, by key.
  final Map<String, Completer<String?>> pending = {};

  /// Keys to warm on entering a conversation, newest first.
  final List<String> newest;

  final revoked = <String>{};

  @override
  bool authorized(String key) => !revoked.contains(key);

  /// How many times each key was loaded.
  final Map<String, int> loads = {};

  final List<String> released = [];

  @override
  int capacity;

  @override
  List<String> newestKeys() => newest;

  @override
  Future<String?> load(String key) {
    loads[key] = (loads[key] ?? 0) + 1;
    final held = pending[key];
    if (held != null) return held.future;
    return Future.value(onDisk[key]);
  }

  @override
  void release(String value) => released.add(value);
}

/// A cache with nothing to say when a value goes.
final class _Lengths extends ConversationCache<String, int> {
  @override
  bool authorized(String key) => true;

  @override
  int get capacity => 1;

  @override
  List<String> newestKeys() => const [];

  @override
  Future<int?> load(String key) async => key.length;
}

void main() {
  late Map<String, String> onDisk;

  setUp(() {
    onDisk = {};
  });

  _Strings cacheWith({int capacity = 2}) {
    final cache = _Strings(
      onDisk: onDisk,
      capacity: capacity,
    );
    addTearDown(cache.dispose);
    return cache;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('lets a value go without a word unless told otherwise', () async {
    final cache = _Lengths();
    addTearDown(cache.dispose);
    await cache.fetch('ab');
    await cache.fetch('abc');

    expect(cache.take('ab'), isNull);
    expect(cache.take('abc'), 3);
  });

  test('has nothing warm to begin with', () {
    expect(cacheWith().take('a'), isNull);
  });

  test('fetches a value once and serves it warm after', () async {
    onDisk['a'] = 'A';
    final cache = cacheWith();

    expect(await cache.fetch('a'), 'A');
    expect(cache.take('a'), 'A');
    expect(cache.loads['a'], 1);
  });

  test('fetches arriving together share one load', () async {
    onDisk['a'] = 'A';
    final cache = cacheWith();
    cache.pending['a'] = Completer<String?>();

    final first = cache.fetch('a');
    final second = cache.fetch('a');
    cache.pending['a']!.complete('A');

    expect(await first, 'A');
    expect(await second, 'A');
    expect(cache.loads['a'], 1);
  });

  test('holds nothing for a key that loads as nothing', () async {
    final cache = cacheWith();

    expect(await cache.fetch('a'), isNull);
    expect(cache.take('a'), isNull);
  });

  test('keeps only the newest, releasing the rest oldest first', () async {
    onDisk.addAll({'a': 'A', 'b': 'B', 'c': 'C'});
    final cache = cacheWith();
    await cache.fetch('a');
    await cache.fetch('b');
    await cache.fetch('c');

    expect(cache.take('a'), isNull);
    expect(cache.take('c'), 'C');
    expect(cache.released, ['A']);
  });

  test('taking a value makes it the newest', () async {
    onDisk.addAll({'a': 'A', 'b': 'B', 'c': 'C'});
    final cache = cacheWith();
    await cache.fetch('a');
    await cache.fetch('b');
    cache.take('a');
    await cache.fetch('c');

    expect(cache.take('a'), 'A');
    expect(cache.released, ['B']);
  });

  test('holding refits to the capacity of the moment', () async {
    onDisk.addAll({'a': 'A', 'b': 'B'});
    final cache = cacheWith();
    await cache.fetch('a');
    await cache.fetch('b');
    cache
      ..capacity = 1
      ..hold('c', 'C');

    expect(cache.take('a'), isNull);
    expect(cache.take('b'), isNull);
    expect(cache.take('c'), 'C');
    expect(cache.released, ['A', 'B']);
  });

  test('warms only the most recent keys, oldest first', () async {
    onDisk.addAll({'a': 'A', 'b': 'B', 'c': 'C'});
    final cache = _Strings(onDisk: onDisk, newest: const ['c', 'b', 'a']);
    addTearDown(cache.dispose);
    await settle();
    expect(cache.loads.keys, ['b', 'c']);
    expect(cache.take('c'), 'C');
  });

  test('a warm hit requires the key to still be selected', () async {
    final cache = cacheWith()..hold('a', 'A');
    cache.revoked.add('a');
    expect(cache.take('a'), isNull);
    expect(await cache.fetch('a'), isNull);
    expect(cache.loads, isEmpty);
  });

  test('a displaced read never lands or publishes', () async {
    final cache = cacheWith();
    cache.pending['a'] = Completer<String?>();
    final landing = cache.fetch('a');
    cache.revoked.add('a');
    cache.pending['a']!.complete('A');
    expect(await landing, isNull);
    expect(cache.released, ['A']);
    expect(cache.take('a'), isNull);
  });

  test('disposal releases warm and late values and stops prewarming', () async {
    onDisk.addAll({'a': 'A', 'b': 'B'});
    final cache = _Strings(onDisk: onDisk, newest: const ['b', 'a'])
      ..hold('c', 'C');
    await cache.dispose();
    await settle();
    expect(cache.disposed, isTrue);
    expect(cache.loads.keys, ['a']);
    expect(cache.released, ['C', 'A']);
  });
}
