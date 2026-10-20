import 'dart:math';

import 'package:best_text/src/core/change_set.dart';

/// Builds random documents and change sets for property tests.
final class RandomEdits {
  RandomEdits(int seed) : _random = Random(seed);

  final Random _random;

  static const _alphabet = ['a', 'b', 'c', ' ', '\n', '😀', '界', 'é', '́'];

  /// A random string of up to [maxLength] units from a mixed alphabet.
  String text({int maxLength = 12}) {
    final length = _random.nextInt(maxLength + 1);
    final buffer = StringBuffer();
    for (var index = 0; index < length; index++) {
      buffer.write(_alphabet[_random.nextInt(_alphabet.length)]);
    }
    return buffer.toString();
  }

  /// A random change against a document of [length].
  Change change(int length) {
    final from = _random.nextInt(length + 1);
    final to = from + _random.nextInt(length - from + 1);
    return Change(from: from, to: to, insert: text(maxLength: 5));
  }

  /// A random set of up to [maxChanges] changes against [length].
  ChangeSet changeSet(int length, {int maxChanges = 4}) {
    final count = _random.nextInt(maxChanges + 1);
    return ChangeSet.of(
      [for (var index = 0; index < count; index++) change(length)],
      length,
    );
  }

  /// A random offset inside `0..length`.
  int offset(int length) => _random.nextInt(length + 1);

  /// A random boolean.
  bool coin() => _random.nextBool();
}
