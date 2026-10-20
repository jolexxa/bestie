import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:val_highlight/val_highlight.dart';

/// Whether a grammar was found for a name or file.
sealed class GrammarLookup {
  const GrammarLookup();
}

/// A grammar was found.
final class GrammarFound extends GrammarLookup {
  /// Found [grammar].
  const GrammarFound(this.grammar);

  /// The grammar.
  final Grammar grammar;
}

/// Nothing in the registry matched.
final class NoGrammar extends GrammarLookup {
  /// Nothing matched.
  const NoGrammar();
}

/// The grammar [registry] knows as [name], or an alias of it.
GrammarLookup grammarNamed(LanguageRegistry registry, String name) =>
    switch (registry.lookup(name)) {
      final grammar? => GrammarFound(grammar),
      null => const NoGrammar(),
    };

/// The grammar [registry] uses for a file called [fileName].
GrammarLookup grammarForFile(LanguageRegistry registry, String fileName) =>
    switch (registry.forFileName(fileName)) {
      final grammar? => GrammarFound(grammar),
      null => const NoGrammar(),
    };

/// Syntax scopes from an incremental highlighter over the whole text.
final class HighlightSource {
  /// Highlights [text] with [grammar], embedding fenced languages through
  /// [registry]; marks carry [layer].
  HighlightSource({
    required Grammar grammar,
    LanguageRegistry? registry,
    String text = '',
    this.layer = HighlightLayer.base,
  }) : _highlighter = IncrementalHighlighter(
         language: grammar,
         text: text,
         registry: registry,
       );

  /// Which layer the marks belong to.
  final HighlightLayer layer;

  final IncrementalHighlighter _highlighter;

  /// The grammar in use; setting another re-highlights everything.
  Grammar get grammar => _highlighter.language;

  set grammar(Grammar value) => _highlighter.language = value;

  /// The text as last highlighted.
  String get text => _highlighter.result.code;

  /// Re-highlights for [text], rescanning only the lines that changed.
  void update(String text) => _highlighter.update(text);

  /// The scope marks overlapping [span].
  Iterable<Decoration> decorationsIn(Span span) sync* {
    final result = _highlighter.result;
    final scopes = result.scopes;
    for (
      var index = result.tokenAt(span.start);
      index < result.tokenCount && result.tokenStart(index) < span.end;
      index++
    ) {
      final scope = scopes.scopeOf(result.tokenStack(index));
      if (scope == null) continue;
      yield Decoration(
        Span(result.tokenStart(index), result.tokenEnd(index)),
        HighlightMark(scope, layer: layer),
      );
    }
  }
}
