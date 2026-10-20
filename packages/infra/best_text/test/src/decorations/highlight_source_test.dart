import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/highlight_source.dart';
import 'package:test/test.dart';
import 'package:val_highlight/languages/dart.dart';
import 'package:val_highlight/languages/json.dart';
import 'package:val_highlight/languages/markdown.dart';
import 'package:val_highlight/val_highlight.dart';

void main() {
  final registry = LanguageRegistry([dartLanguage, jsonLanguage]);

  group('grammar lookups', () {
    test('find a grammar by name or alias', () {
      expect(grammarNamed(registry, 'dart'), isA<GrammarFound>());
      expect(
        (grammarNamed(registry, 'Dart') as GrammarFound).grammar,
        dartLanguage,
      );
      expect(grammarNamed(registry, 'cobol'), const NoGrammar());
    });

    test('find a grammar by file name', () {
      expect(
        (grammarForFile(registry, 'main.dart') as GrammarFound).grammar,
        dartLanguage,
      );
      expect(grammarForFile(registry, 'notes.txt'), const NoGrammar());
    });
  });

  group('HighlightSource', () {
    test('yields a scope mark per highlighted token in the window', () {
      final source = HighlightSource(
        grammar: dartLanguage,
        text: 'final x = "hi";',
      );
      final marks = source.decorationsIn(const Span(0, 15)).toList();
      expect(
        marks,
        contains(const Decoration(Span(0, 5), HighlightMark('keyword'))),
      );
      expect(
        marks,
        contains(const Decoration(Span(10, 14), HighlightMark('string'))),
      );
      expect(marks.every((mark) => mark.kind is HighlightMark), isTrue);
    });

    test('starts at the token under the window and stops past it', () {
      final source = HighlightSource(
        grammar: dartLanguage,
        text: 'final x = "hi";\nfinal y = 2;',
      );
      final marks = source.decorationsIn(const Span(16, 28)).toList();
      expect(marks.first.span.start, 16);
      expect(marks.every((mark) => mark.span.start < 28), isTrue);
    });

    test('updates incrementally and reports its text', () {
      final source = HighlightSource(grammar: dartLanguage)..update('var a;');
      expect(source.text, 'var a;');
      expect(
        source.decorationsIn(const Span(0, 6)).first,
        const Decoration(Span(0, 3), HighlightMark('keyword')),
      );
    });

    test('switching grammar re-highlights', () {
      final source = HighlightSource(grammar: dartLanguage, text: '{"a": 1}');
      expect(source.grammar, dartLanguage);
      source.grammar = jsonLanguage;
      expect(source.grammar, jsonLanguage);
      final scopes = {
        for (final mark in source.decorationsIn(const Span(0, 8)))
          (mark.kind as HighlightMark).scope,
      };
      expect(scopes, contains('number'));
    });

    test('tags marks with its layer and embeds fenced languages', () {
      final source = HighlightSource(
        grammar: markdownLanguage,
        registry: registry,
        text: '```dart\nfinal x = 1;\n```\n',
        layer: HighlightLayer.region,
      );
      final marks = source.decorationsIn(const Span(0, 25)).toList();
      expect(
        marks,
        contains(
          const Decoration(
            Span(8, 13),
            HighlightMark('keyword', layer: HighlightLayer.region),
          ),
        ),
      );
    });
  });
}
