import 'package:best_text/src/core/span.dart';
import 'package:meta/meta.dart';

/// A character that opens a token when it starts a word.
@immutable
final class Sigil {
  /// Tokens open with [character]; with [firstTokenOnly] only when nothing
  /// but whitespace comes before it.
  const Sigil(this.character, {this.firstTokenOnly = false})
    : assert(character.length == 1, 'a sigil is one character');

  /// The character that opens the token.
  final String character;

  /// Whether the sigil counts only as the first token of the text.
  final bool firstTokenOnly;

  @override
  bool operator ==(Object other) =>
      other is Sigil &&
      other.character == character &&
      other.firstTokenOnly == firstTokenOnly;

  @override
  int get hashCode => Object.hash(character, firstTokenOnly);

  @override
  String toString() => 'Sigil($character${firstTokenOnly ? ', first' : ''})';
}

/// A sigil and the body after it, up to the next whitespace.
@immutable
final class Token {
  /// The token covering [span], opened by [sigil] and followed by [body].
  const Token({required this.span, required this.sigil, required this.body});

  /// Where the token sits, sigil included.
  final Span span;

  /// The sigil that opened it.
  final Sigil sigil;

  /// The text after the sigil.
  final String body;

  @override
  bool operator ==(Object other) =>
      other is Token &&
      other.span == span &&
      other.sigil == sigil &&
      other.body == body;

  @override
  int get hashCode => Object.hash(span, sigil, body);

  @override
  String toString() => 'Token($span, ${sigil.character}$body)';
}

/// Finds sigil tokens in text.
///
/// A token is a sigil at the start of a word followed by everything up to
/// the next whitespace, so an address or a shell variable inside a word is
/// never one.
final class Tokenizer {
  /// Finds tokens opened by any of [sigils].
  Tokenizer(this.sigils)
    : _pattern = RegExp(
        '(?:^|(?<=\\s))([${sigils.map(_escape).join()}])(\\S*)',
        unicode: true,
      );

  /// The sigils that open tokens.
  final List<Sigil> sigils;

  final RegExp _pattern;

  /// Every token in [text], in order.
  List<Token> tokenize(String text) {
    if (sigils.isEmpty) return const [];
    final firstWord = text.indexOf(RegExp(r'\S'));
    return [
      for (final match in _pattern.allMatches(text))
        if (_sigilFor(match.group(1)!) case final sigil
            when !sigil.firstTokenOnly || match.start == firstWord)
          Token(
            span: Span(match.start, match.end),
            sigil: sigil,
            body: match.group(2)!,
          ),
    ];
  }

  /// The token the cursor at [offset] is editing: one that starts before
  /// the offset and ends at or after it.
  static Token? tokenAt(List<Token> tokens, int offset) {
    for (final token in tokens) {
      if (token.span.start < offset && offset <= token.span.end) return token;
    }
    return null;
  }

  Sigil _sigilFor(String character) =>
      sigils.firstWhere((sigil) => sigil.character == character);

  static String _escape(Sigil sigil) => RegExp.escape(sigil.character);
}
