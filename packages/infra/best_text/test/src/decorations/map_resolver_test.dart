import 'package:best_text/src/decorations/map_resolver.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/tokenizer.dart';
import 'package:test/test.dart';

void main() {
  const resolver = MapResolver(Sigil('@'), {
    'readme.md': 'README',
    'recipes/': 'recipes',
    'src/main.dart': 'main',
  });

  group('MapResolver', () {
    test('resolves the bodies it knows', () async {
      expect(await resolver.resolve('readme.md'), const Resolved());
      expect(await resolver.resolve('nope'), const Unknown());
    });

    test('suggests bodies by prefix, ignoring case', () async {
      expect(await resolver.suggest('RE'), const [
        Suggestion(body: 'readme.md', label: 'README'),
        Suggestion(body: 'recipes/', label: 'recipes'),
      ]);
      expect(await resolver.suggest('x'), isEmpty);
    });
  });

  group('Suggestion', () {
    test('labels itself with its body by default and compares by value', () {
      const suggestion = Suggestion(body: 'a');
      expect(suggestion.label, 'a');
      expect(suggestion, const Suggestion(body: 'a', label: 'a'));
      expect(suggestion.hashCode, const Suggestion(body: 'a').hashCode);
      expect(suggestion, isNot(const Suggestion(body: 'a', label: 'b')));
      expect(suggestion.toString(), 'Suggestion(a)');
    });
  });
}
