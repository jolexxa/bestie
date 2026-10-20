import 'dart:async';

import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockResolver extends Mock implements Resolver {}

const at = Sigil('@');
const real = Token(span: Span(0, 5), sigil: at, body: 'real');
const fake = Token(span: Span(6, 11), sigil: at, body: 'fake');
const typed = Token(span: Span(12, 14), sigil: at, body: 'r');

void main() {
  late ResolutionCache cache;

  setUp(() async {
    final resolver = _MockResolver();
    when(() => resolver.sigil).thenReturn(at);
    when(
      () => resolver.resolve('real'),
    ).thenAnswer((_) async => const Resolved());
    when(
      () => resolver.resolve('fake'),
    ).thenAnswer((_) async => const Unknown());
    when(() => resolver.resolve('r')).thenAnswer((_) async => const Resolved());
    cache = ResolutionCache([resolver])
      ..lookup(real)
      ..lookup(fake)
      ..lookup(typed);
    await Future<void>.delayed(Duration.zero);
  });

  group('TokenSource', () {
    test('derives draft, chip and plain', () {
      final source = TokenSource(
        tokens: const [real, fake, typed],
        cache: cache,
        underEdit: typed.span,
      );
      expect(source.stateOf(real), const Chip());
      expect(source.stateOf(fake), const Plain());
      expect(source.stateOf(typed), const Draft());
    });

    test('a pending answer is plain', () {
      const pending = Token(span: Span(0, 2), sigil: at, body: 'p');
      final resolver = _MockResolver();
      when(() => resolver.sigil).thenReturn(at);
      when(
        () => resolver.resolve('p'),
      ).thenAnswer((_) => Completer<Verdict>().future);
      final source = TokenSource(
        tokens: const [pending],
        cache: ResolutionCache([resolver]),
      );
      expect(source.stateOf(pending), const Plain());
    });

    test('chips are the atoms', () {
      final source = TokenSource(
        tokens: const [real, fake, typed],
        cache: cache,
        underEdit: typed.span,
      );
      expect(source.atoms.spans, [real.span]);
    });

    test('decorates chips and drafts in the window, never plain tokens', () {
      final source = TokenSource(
        tokens: const [real, fake, typed],
        cache: cache,
        underEdit: typed.span,
      );
      expect(source.decorationsIn(const Span(0, 20)).toList(), [
        Decoration(real.span, const TokenMark(Chip())),
        Decoration(typed.span, const TokenMark(Draft())),
      ]);
      expect(source.decorationsIn(const Span(12, 20)).toList(), [
        Decoration(typed.span, const TokenMark(Draft())),
      ]);
    });
  });

  group('TokenState', () {
    test('values compare by type', () {
      expect(const Draft(), const Draft());
      expect(const Draft().hashCode, const Draft().hashCode);
      expect(const Draft().toString(), 'Draft()');
      expect(const Chip(), const Chip());
      expect(const Chip().hashCode, const Chip().hashCode);
      expect(const Chip().toString(), 'Chip()');
      expect(const Plain(), const Plain());
      expect(const Plain().hashCode, const Plain().hashCode);
      expect(const Plain().toString(), 'Plain()');
      expect(const Chip(), isNot(const Plain()));
    });
  });
}
