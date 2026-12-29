import 'dart:async';

import 'package:cancellation/cancellation.dart';
import 'package:test/test.dart';

void main() {
  test(
    'a cancellation request reaches current and late listeners once',
    () async {
      final source = CancellationTokenSource();
      final token = source.token;
      expect(token.isCancellationRequested, isFalse);
      var signals = 0;
      unawaited(token.cancelled.then((_) => signals++));
      source.cancel();
      expect(token.isCancellationRequested, isTrue);
      source.cancel();
      await token.cancelled;
      expect(signals, 1);
    },
  );

  test('cancellation before handing out a token stays visible', () async {
    final source = CancellationTokenSource()..cancel();
    expect(source.token.isCancellationRequested, isTrue);
    await source.token.cancelled;
  });

  test('unrelated operations and the default token stay active', () async {
    final other = CancellationTokenSource();
    for (final token in [CancellationToken.none, other.token]) {
      unawaited(token.cancelled.then((_) => fail('Unexpected cancellation')));
    }
    CancellationTokenSource().cancel();
    await pumpEventQueue();
    expect(other.token.isCancellationRequested, isFalse);
    expect(CancellationToken.none.isCancellationRequested, isFalse);
  });
}
