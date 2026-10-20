import 'dart:async';

import 'package:best_text/src/core/editing_ops.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/popup_state.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockResolver extends Mock implements Resolver {}

const at = Sigil('@');
const items = [Suggestion(body: 'a'), Suggestion(body: 'b')];
const open = Open('@', items, 0);

void main() {
  group('PopupState', () {
    test('starts closed and opens through loading when results match', () {
      expect(PopupState.initial, const Closed());
      final loading = PopupState.initial.on(const QueryChanged('@'));
      expect(loading, const Loading('@'));
      expect(loading.on(const ResultsArrived('@x', items)), loading);
      expect(loading.on(const ResultsArrived('@', items)), open);
      expect(loading.on(const ResultsArrived('@', [])), const Closed());
    });

    test('closed ignores everything but a query', () {
      const closed = Closed();
      expect(closed.on(const QueryChanged(null)), closed);
      expect(closed.on(const ResultsArrived('@', items)), closed);
      expect(closed.on(const MoveHighlight(Direction.forward)), closed);
      expect(closed.on(const Dismiss()), closed);
    });

    test('loading follows the query and closes on dismiss or no token', () {
      const loading = Loading('@a');
      expect(loading.on(const QueryChanged('@ab')), const Loading('@ab'));
      expect(loading.on(const QueryChanged(null)), const Closed());
      expect(loading.on(const Dismiss()), const Closed());
      expect(loading.on(const MoveHighlight(Direction.forward)), loading);
    });

    test('open moves the highlight with wrapping', () {
      expect(
        open.on(const MoveHighlight(Direction.forward)),
        const Open('@', items, 1),
      );
      expect(
        open
            .on(const MoveHighlight(Direction.forward))
            .on(const MoveHighlight(Direction.forward)),
        open,
      );
      expect(
        open.on(const MoveHighlight(Direction.backward)),
        const Open('@', items, 1),
      );
      expect(open.chosen, const Suggestion(body: 'a'));
    });

    test('open reloads for a new query, keeps the same one, and closes', () {
      expect(open.on(const QueryChanged('@a')), const Loading('@a'));
      expect(open.on(const QueryChanged('@')), open);
      expect(open.on(const QueryChanged(null)), const Closed());
      expect(open.on(const Dismiss()), const Closed());
      expect(
        open.on(const ResultsArrived('@', [Suggestion(body: 'c')])),
        const Open('@', [Suggestion(body: 'c')], 0),
      );
      expect(open.on(const ResultsArrived('@', [])), const Closed());
      expect(open.on(const ResultsArrived('@z', [])), open);
    });

    test('states compare by value', () {
      expect(const Closed().hashCode, const Closed().hashCode);
      expect(const Closed().toString(), 'Closed()');
      expect(const Loading('@').hashCode, const Loading('@').hashCode);
      expect(const Loading('@').toString(), 'Loading(@)');
      expect(open.hashCode, const Open('@', items, 0).hashCode);
      expect(open, isNot(const Open('@', items, 1)));
      expect(open, isNot(const Open('@', [Suggestion(body: 'a')], 0)));
      expect(
        open,
        isNot(
          const Open('@', [Suggestion(body: 'x'), Suggestion(body: 'b')], 0),
        ),
      );
      expect(open.toString(), 'Open(@, 2 items, 0)');
    });
  });

  group('Suggester', () {
    late _MockResolver resolver;

    setUp(() {
      resolver = _MockResolver();
      when(() => resolver.sigil).thenReturn(at);
      when(() => resolver.suggest(any())).thenAnswer(
        (invocation) async => [
          Suggestion(body: invocation.positionalArguments.first as String),
        ],
      );
    });

    test('asks after the debounce and reports the query answered', () {
      fakeAsync((async) {
        final results = <String>[];
        final suggester = Suggester(
          [resolver],
          debounce: const Duration(milliseconds: 100),
          onResults: (query, items) =>
              results.add('$query:${items.single.body}'),
        );
        const token = Token(span: Span(0, 3), sigil: at, body: 'ab');
        suggester.suggestFor(token);
        async.elapse(const Duration(milliseconds: 50));
        suggester.suggestFor(
          const Token(span: Span(0, 4), sigil: at, body: 'abc'),
        );
        async.elapse(const Duration(milliseconds: 150));
        expect(results, ['@abc:abc']);
        verifyNever(() => resolver.suggest('ab'));
        suggester.dispose();
      });
    });

    test('cancel drops the pending ask and dispose drops late answers', () {
      fakeAsync((async) {
        var answered = 0;
        final suggester = Suggester(
          [resolver],
          debounce: const Duration(milliseconds: 10),
          onResults: (_, _) => answered++,
        );
        const token = Token(span: Span(0, 2), sigil: at, body: 'a');
        suggester
          ..suggestFor(token)
          ..cancel();
        async.elapse(const Duration(milliseconds: 20));
        expect(answered, 0);
        final slow = Completer<List<Suggestion>>();
        when(() => resolver.suggest('a')).thenAnswer((_) => slow.future);
        suggester.suggestFor(token);
        async.elapse(const Duration(milliseconds: 20));
        suggester.dispose();
        slow.complete(const []);
        async.flushMicrotasks();
        expect(answered, 0);
      });
    });

    test('names a token query by sigil and body', () {
      expect(
        Suggester.queryOf(const Token(span: Span(0, 2), sigil: at, body: 'x')),
        '@x',
      );
    });
  });
}
