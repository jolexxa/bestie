import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';

/// Returns a [HighlightTheme] derived from [appTheme]'s semantic palette.
/// Results are memoized by [AppThemeData] identity, so the same theme
/// instance reused across builds returns the same [HighlightTheme] instance —
/// keeping `highlightSpan`'s LRU cache effective.
HighlightTheme syntaxThemeFor(AppThemeData appTheme) {
  final cached = _cache[appTheme];
  if (cached != null) return cached;
  final derived = _derive(appTheme);
  _cache[appTheme] = derived;
  return derived;
}

final _cache = Expando<HighlightTheme>('appThemeSyntaxTheme');

HighlightTheme _derive(AppThemeData theme) {
  final keyword = TextStyle(
    color: theme.codeKeyword,
    fontWeight: FontWeight.bold,
  );
  final type = TextStyle(color: theme.codeType, fontStyle: FontStyle.italic);
  final string = TextStyle(color: theme.success.text);
  final name = TextStyle(color: theme.accent.text);
  final comment = TextStyle(
    color: theme.textFaint,
    fontStyle: FontStyle.italic,
  );
  return HighlightTheme(
    background: theme.surfaceRaised,
    fallback: TextStyle(color: theme.text),
    styles: {
      'keyword': keyword,
      'meta.keyword': keyword,
      'variable.language': TextStyle(
        color: theme.codeKeyword,
        fontStyle: FontStyle.italic,
      ),
      'operator': TextStyle(color: theme.text),
      'variable': TextStyle(color: theme.text),

      'type': type,
      'title.class': type,
      'class': type,
      'built_in': TextStyle(color: theme.codeType),

      'number': TextStyle(color: theme.codeNumber),
      'params': TextStyle(
        color: theme.warning.text,
        fontStyle: FontStyle.italic,
      ),
      'regexp': TextStyle(color: theme.danger.text),

      'string': string,
      'symbol': string,
      'meta.string': string,
      'attr': TextStyle(color: theme.success.text, fontStyle: FontStyle.italic),
      'attribute': string,
      'selector-id': string,
      'selector-class': string,
      'selector-pseudo': string,

      'literal': name,
      'variable.constant': name,
      'title': name,
      'title.function': name,
      'function': name,
      'section': TextStyle(
        color: theme.accent.text,
        fontWeight: FontWeight.bold,
      ),
      'tag': name,
      'name': name,
      'bullet': name,
      'formula': name,
      'selector-tag': name,
      'selector-attr': name,
      'template-tag': name,
      'template-variable': name,

      'comment': comment,
      'doctag': TextStyle(color: theme.textFaint, fontWeight: FontWeight.bold),
      'quote': comment,
      'meta': TextStyle(color: theme.textMuted),

      'emphasis': const TextStyle(fontStyle: FontStyle.italic),
      'strong': const TextStyle(fontWeight: FontWeight.bold),
      'link': TextStyle(
        color: theme.info.text,
        decoration: TextDecoration.underline,
      ),

      // Diff scopes (when highlight.js detects a diff language; DiffView paints
      // its own colors).
      'addition': TextStyle(color: theme.diffAddedSign),
      'deletion': TextStyle(color: theme.diffRemovedSign),
    },
  );
}
