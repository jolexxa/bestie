import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:test/test.dart';

const at = Sigil('@');
const slash = Sigil('/', firstTokenOnly: true);

void main() {
  final tokenizer = Tokenizer(const [at, slash]);

  group('Tokenizer', () {
    test('finds a sigil at a word start and its body up to whitespace', () {
      expect(tokenizer.tokenize('look at @src/foo.dart now'), const [
        Token(span: Span(8, 21), sigil: at, body: 'src/foo.dart'),
      ]);
    });

    test('ignores a sigil inside a word', () {
      expect(tokenizer.tokenize(r'mail joe@x.com or $HOME'), isEmpty);
    });

    test('takes a first-token sigil only at the start of the text', () {
      expect(tokenizer.tokenize('  /help me'), const [
        Token(span: Span(2, 7), sigil: slash, body: 'help'),
      ]);
      expect(tokenizer.tokenize('please /help me'), isEmpty);
    });

    test('allows an empty body and tokens on every line', () {
      expect(tokenizer.tokenize('@\n@b'), const [
        Token(span: Span(0, 1), sigil: at, body: ''),
        Token(span: Span(2, 4), sigil: at, body: 'b'),
      ]);
    });

    test('finds nothing without sigils', () {
      expect(Tokenizer(const []).tokenize('@a'), isEmpty);
    });

    test('names the token the cursor is typing in', () {
      final tokens = tokenizer.tokenize('a @bc d');
      expect(Tokenizer.tokenAt(tokens, 2), isNull);
      expect(Tokenizer.tokenAt(tokens, 3), tokens.single);
      expect(Tokenizer.tokenAt(tokens, 5), tokens.single);
      expect(Tokenizer.tokenAt(tokens, 6), isNull);
    });
  });

  group('Sigil and Token', () {
    test('compare by value', () {
      expect(at, const Sigil('@'));
      expect(at.hashCode, const Sigil('@').hashCode);
      expect(at, isNot(const Sigil('@', firstTokenOnly: true)));
      expect(at.toString(), 'Sigil(@)');
      expect(slash.toString(), 'Sigil(/, first)');
      const token = Token(span: Span(0, 2), sigil: at, body: 'a');
      expect(token, const Token(span: Span(0, 2), sigil: at, body: 'a'));
      expect(
        token.hashCode,
        const Token(span: Span(0, 2), sigil: at, body: 'a').hashCode,
      );
      expect(token, isNot(const Token(span: Span(0, 2), sigil: at, body: 'b')));
      expect(token.toString(), 'Token(Span(0, 2), @a)');
    });
  });
}
