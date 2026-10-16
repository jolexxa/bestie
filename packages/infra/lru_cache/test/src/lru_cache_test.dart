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

  test('replacing a value releases the old one', () {
    cache
      ..put('a', 'A')
      ..put('a', 'AA');

    expect(released, ['A']);
    expect(cache.length, 1);
    expect(cache.take('a'), 'AA');
  });

  test('putting the same value again releases nothing', () {
    const same = 'A';
    cache
      ..put('a', same)
      ..put('a', same);

    expect(released, isEmpty);
    expect(cache.length, 1);
  });

  test('putting again makes a value the most recently used', () {
    cache
      ..put('a', 'A')
      ..put('b', 'B')
      ..put('a', 'A')
      ..put('c', 'C');

    expect(cache.contains('a'), isTrue);
    expect(cache.contains('b'), isFalse);
  });

  test('lowering the capacity refits at once', () {
    cache
      ..put('a', 'A')
      ..put('b', 'B')
      ..capacity = 1;

    expect(cache.capacity, 1);
    expect(cache.contains('a'), isFalse);
    expect(cache.contains('b'), isTrue);
    expect(released, ['A']);
  });

  test('a capacity of nothing holds nothing', () {
    cache
      ..capacity = 0
      ..put('a', 'A');

    expect(cache.length, 0);
    expect(released, ['A']);
  });

  test('clear releases everything, oldest first', () {
    cache
      ..put('a', 'A')
      ..put('b', 'B')
      ..clear();

    expect(cache.length, 0);
    expect(released, ['A', 'B']);
  });

  test('a cache without a release hook just forgets', () {
    final counted = LruCache<int, int>(capacity: 1)
      ..put(1, 1)
      ..put(2, 2);

    expect(counted.contains(1), isFalse);
    expect(counted.length, 1);
  });
}
