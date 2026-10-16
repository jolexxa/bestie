import 'package:lru_cache/lru_cache.dart';
import 'package:test/test.dart';

void main() {
  late List<String> released;
  late LruCache<String, String> cache;

  setUp(() {
    released = [];
    cache = LruCache<String, String>(capacity: 2, release: released.add);
  });

  test('holds what fits', () {
    cache
      ..put('a', 'A')
      ..put('b', 'B');

    expect(cache.length, 2);
    expect(cache.contains('a'), isTrue);
    expect(released, isEmpty);
  });

  test('lets go of the oldest first when full', () {
    cache
      ..put('a', 'A')
      ..put('b', 'B')
      ..put('c', 'C');

    expect(cache.contains('a'), isFalse);
    expect(cache.contains('b'), isTrue);
    expect(cache.contains('c'), isTrue);
    expect(released, ['A']);
  });

  test('taking a value makes it the most recently used', () {
    cache
      ..put('a', 'A')
      ..put('b', 'B');
    expect(cache.take('a'), 'A');

    cache.put('c', 'C');

    expect(cache.contains('a'), isTrue);
    expect(cache.contains('b'), isFalse);
    expect(released, ['B']);
  });

  test('taking what is not held gives nothing', () {
    expect(cache.take('missing'), isNull);
  });

  test('a value put pinned is held from the moment it lands', () {
    cache
      ..capacity = 1
      ..put('a', 'A')
      ..put('b', 'B', pinned: true);

    expect(cache.contains('a'), isFalse);
    expect(cache.contains('b'), isTrue);

    cache
      ..unpin('b')
      ..put('c', 'C');

    expect(cache.contains('b'), isFalse);
    expect(released, ['A', 'B']);
  });

  test('a pinned value survives any capacity', () {
    cache
      ..put('a', 'A')
      ..pin('a')
      ..put('b', 'B')
      ..put('c', 'C');

    expect(cache.contains('a'), isTrue);
    expect(cache.contains('b'), isFalse);
    expect(cache.take('a'), 'A');

    cache.capacity = 0;
    expect(cache.contains('a'), isTrue);
    expect(cache.contains('c'), isFalse);

    cache.unpin('a');
    expect(cache.contains('a'), isFalse);
    expect(released, ['B', 'C', 'A']);
  });

  test('a pinned value counts against the capacity', () {
    cache
      ..capacity = 1
      ..put('a', 'A')
      ..pin('a')
      ..put('b', 'B');

    expect(cache.contains('a'), isTrue);
    expect(cache.contains('b'), isFalse);
    expect(released, ['B']);
  });

  test('pins are counted', () {
    cache
      ..put('a', 'A')
      ..pin('a')
      ..pin('a')
      ..capacity = 0
      ..unpin('a');
    expect(cache.contains('a'), isTrue);

    cache.unpin('a');
    expect(cache.contains('a'), isFalse);
  });

  test('an unpinned value comes back as the most recently used', () {
    cache
      ..put('a', 'A')
      ..pin('a')
      ..put('b', 'B')
      ..unpin('a')
      ..put('c', 'C');

    expect(cache.contains('a'), isTrue);
    expect(cache.contains('b'), isFalse);
  });

  test('pinning or unpinning what is not held does nothing', () {
    cache
      ..pin('missing')
      ..unpin('missing')
      ..put('a', 'A')
      ..unpin('a');

    expect(cache.length, 1);
    expect(released, isEmpty);
  });

  test('replacing a value releases the old one and keeps its pins', () {
    cache
      ..put('a', 'A')
      ..pin('a')
      ..put('a', 'AA')
      ..capacity = 0;

    expect(released, ['A']);
    expect(cache.contains('a'), isTrue);
    expect(cache.take('a'), 'AA');
  });

  test('replacing an unpinned value releases the old one', () {
    cache
      ..put('a', 'A')
      ..put('a', 'AA');

    expect(released, ['A']);
    expect(cache.length, 1);
  });

  test('putting the same value again releases nothing', () {
    const same = 'A';
    cache
      ..put('a', same)
      ..put('a', same);

    expect(released, isEmpty);
    expect(cache.length, 1);
  });

  test('lowering the capacity refits at once', () {
    cache
      ..put('a', 'A')
      ..put('b', 'B')
      ..capacity = 1;

    expect(cache.capacity, 1);
    expect(cache.contains('a'), isFalse);
    expect(cache.contains('b'), isTrue);
  });

  test('clear releases everything, pinned or not', () {
    cache
      ..put('a', 'A')
      ..pin('a')
      ..put('b', 'B')
      ..clear();

    expect(cache.length, 0);
    expect(released, unorderedEquals(['A', 'B']));
  });

  test('a cache without a release hook just forgets', () {
    final counted = LruCache<int, int>(capacity: 1)
      ..put(1, 1)
      ..put(2, 2);

    expect(counted.contains(1), isFalse);
    expect(counted.length, 1);
  });
}
