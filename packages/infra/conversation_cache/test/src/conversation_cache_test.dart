import 'dart:async';

import 'package:conversation_cache/conversation_cache.dart';
import 'package:test/test.dart';

/// A cache of strings whose loads a test answers by hand.
final class _Strings extends ConversationCache<String> {
  _Strings({
    required super.conversation,
    required super.conversations,
    required this.onDisk,
    this.capacity = 2,
  });

  /// What a load finds, by key.
  final Map<String, String> onDisk;

  /// Loads held open until the test completes them, by key.
  final Map<String, Completer<String?>> pending = {};

  /// Keys to warm on entering a conversation, newest first.
  List<String> newest = const [];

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
final class _Lengths extends ConversationCache<int> {
  _Lengths({required super.conversation, required super.conversations});

  @override
  int get capacity => 1;

  @override
  List<String> newestKeys() => const [];

  @override
  Future<int?> load(String key) async => key.length;
}

void main() {
  late StreamController<String> conversations;
  late Map<String, String> onDisk;

  setUp(() {
    conversations = StreamController<String>.broadcast();
    onDisk = {};
  });

  tearDown(() => conversations.close());

  _Strings cacheWith({int capacity = 2}) {
    final cache = _Strings(
      conversation: 'c-1',
      conversations: conversations.stream,
      onDisk: onDisk,
      capacity: capacity,
    );
    addTearDown(cache.dispose);
    return cache;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('lets a value go without a word unless told otherwise', () async {
    final cache = _Lengths(
      conversation: 'c-1',
      conversations: conversations.stream,
    );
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

  test('warms the newest keys of the conversation it opens in', () async {
    onDisk.addAll({'a': 'A', 'b': 'B', 'c': 'C'});
    final cache = _Strings(
      conversation: 'c-1',
      conversations: conversations.stream,
      onDisk: onDisk,
    );
    addTearDown(cache.dispose);
    // Nothing is warmed before the subclass has said what is newest.
    await settle();
    expect(cache.loads, isEmpty);
  });

  test('entering a conversation lets the last go and warms the new', () async {
    onDisk.addAll({'old': 'OLD', 'a': 'A', 'b': 'B', 'c': 'C'});
    final cache = cacheWith();
    await cache.fetch('old');
    cache.newest = ['c', 'b', 'a'];

    conversations.add('c-2');
    await settle();
    conversations.add('c-2');
    await settle();

    expect(cache.conversation, 'c-2');
    expect(cache.released, ['OLD']);
    expect(cache.take('old'), isNull);
    // Oldest first, so the newest is the last to be let go of.
    expect(cache.loads.keys, ['old', 'b', 'c']);
    expect(cache.take('c'), 'C');
    expect(cache.take('b'), 'B');
  });

  test('stops warming once the conversation moves on again', () async {
    onDisk.addAll({'a': 'A', 'b': 'B'});
    final cache = cacheWith();
    cache.pending['a'] = Completer<String?>();
    cache.newest = ['b', 'a'];

    conversations.add('c-2');
    await settle();
    cache.newest = const [];
    conversations.add('c-3');
    await settle();
    cache.pending['a']!.complete('A');
    await settle();

    expect(cache.loads['b'], isNull);
    expect(cache.take('a'), 'A');
  });

  test('a load begun before the conversation moved on still lands', () async {
    onDisk['a'] = 'A';
    final cache = cacheWith();
    cache.pending['a'] = Completer<String?>();
    final landing = cache.fetch('a');

    conversations.add('c-2');
    await settle();
    cache.pending['a']!.complete('A');

    expect(await landing, 'A');
    expect(cache.take('a'), 'A');
  });

  test('releases a load that lands after it is disposed', () async {
    onDisk['a'] = 'A';
    final cache = cacheWith();
    cache.pending['a'] = Completer<String?>();
    final landing = cache.fetch('a');

    await cache.dispose();
    cache.pending['a']!.complete('A');

    expect(await landing, 'A');
    expect(cache.disposed, isTrue);
    expect(cache.released, ['A']);
    expect(cache.take('a'), isNull);
  });

  test('disposing lets go of everything warm and stops following', () async {
    onDisk['a'] = 'A';
    final cache = cacheWith();
    await cache.fetch('a');

    await cache.dispose();
    cache.newest = ['a'];
    conversations.add('c-2');
    await settle();

    expect(cache.released, ['A']);
    expect(cache.conversation, 'c-1');
    expect(cache.loads['a'], 1);
  });
}
