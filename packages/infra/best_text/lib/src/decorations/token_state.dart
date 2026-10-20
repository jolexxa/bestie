import 'package:best_text/src/core/atomic_ranges.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:meta/meta.dart';

/// How a token shows: as the text being typed, as a chip, or as nothing
/// special.
@immutable
sealed class TokenState {
  const TokenState();
}

/// The token is being typed.
final class Draft extends TokenState {
  /// Under edit.
  const Draft();

  @override
  bool operator ==(Object other) => other is Draft;

  @override
  int get hashCode => (Draft).hashCode;

  @override
  String toString() => 'Draft()';
}

/// The token resolved and reads as one unit.
final class Chip extends TokenState {
  /// Resolved.
  const Chip();

  @override
  bool operator ==(Object other) => other is Chip;

  @override
  int get hashCode => (Chip).hashCode;

  @override
  String toString() => 'Chip()';
}

/// The token is ordinary text.
final class Plain extends TokenState {
  /// Unresolved.
  const Plain();

  @override
  bool operator ==(Object other) => other is Plain;

  @override
  int get hashCode => (Plain).hashCode;

  @override
  String toString() => 'Plain()';
}

/// Derives each token's display state from the one under edit and the
/// resolver cache, and decorates the text with it.
final class TokenSource {
  /// Shows [tokens], the one at [underEdit] as a draft, the rest as chips
  /// where [cache] says they resolved.
  const TokenSource({
    required this.tokens,
    required this.cache,
    this.underEdit,
  });

  /// Every token in the text.
  final List<Token> tokens;

  /// Where each token's answer comes from.
  final ResolutionCache cache;

  /// The span of the token being typed, if any.
  final Span? underEdit;

  /// How [token] shows.
  TokenState stateOf(Token token) {
    if (token.span == underEdit) return const Draft();
    return switch (cache.lookup(token)) {
      Resolved() => const Chip(),
      Unknown() || Pending() => const Plain(),
    };
  }

  /// The spans of every chip, which the cursor steps over.
  AtomicRanges get atoms => AtomicRanges([
    for (final token in tokens)
      if (stateOf(token) case Chip()) token.span,
  ]);

  /// The draft and chip marks overlapping [span].
  Iterable<Decoration> decorationsIn(Span span) => [
    for (final token in tokens)
      if (token.span.overlaps(span))
        if (stateOf(token) case final state when state is! Plain)
          Decoration(token.span, TokenMark(state)),
  ];
}
