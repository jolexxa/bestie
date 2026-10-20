import 'dart:async';

import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockResolver extends Mock implements Resolver {}

const at = Sigil('@');
const token = Token(span: Span(0, 4), sigil: at, body: 'abc');

void main() {
  late _MockResolver resolver;
  late ResolutionCache cache;

  setUp(() {
    resolver = _MockResolver();
    when(() => resolver.sigil).thenReturn(at);
    cache = ResolutionCache([resolver]);
  });

  group('ResolutionCache', () {
    test('lists the sigils it answers for', () {
      expect(cache.sigils, [at]);
    });

    test('asks the resolver once and remembers the answer', () async {
      final answer = Completer<Verdict>();
      when(() => resolver.resolve('abc')).thenAnswer((_) => answer.future);
      var notified = 0;
      cache.addListener(() => notified++);
      expect(cache.lookup(token), const Pending());
      expect(cache.lookup(token), const Pending());
      answer.complete(const Resolved());
      await Future<void>.delayed(Duration.zero);
      expect(cache.lookup(token), const Resolved());
      expect(notified, 1);
      verify(() => resolver.resolve('abc')).called(1);
    });

    test('drops a late answer after dispose and stops listeners', () async {
      final answer = Completer<Verdict>();
      when(() => resolver.resolve('abc')).thenAnswer((_) => answer.future);
      var notified = 0;
      void listener() => notified++;
      cache
        ..addListener(listener)
        ..lookup(token)
        ..removeListener(listener)
        ..dispose();
      answer.complete(const Unknown());
      await Future<void>.delayed(Duration.zero);
      expect(notified, 0);
      expect(cache.lookup(token), const Pending());
    });
  });

  group('Resolution', () {
    test('values compare by type', () {
      expect(const Resolved(), const Resolved());
      expect(const Resolved().hashCode, const Resolved().hashCode);
      expect(const Resolved().toString(), 'Resolved()');
      expect(const Unknown(), const Unknown());
      expect(const Unknown().hashCode, const Unknown().hashCode);
      expect(const Unknown().toString(), 'Unknown()');
      expect(const Pending(), const Pending());
      expect(const Pending().hashCode, const Pending().hashCode);
      expect(const Pending().toString(), 'Pending()');
      expect(const Resolved(), isNot(const Unknown()));
    });
  });
}
