part of 'app_theme.dart';

HighlightTheme _syntaxFor(AppThemeData theme) {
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
      'variable.language': TextStyle(
        color: theme.codeKeyword,
        fontStyle: FontStyle.italic,
      ),
      'operator': TextStyle(color: theme.text),
      'variable': TextStyle(color: theme.text),

      'type': type,
      'type.builtin': TextStyle(color: theme.codeType),

      'number': TextStyle(color: theme.codeNumber),
      'regexp': TextStyle(color: theme.danger.text),
      'invalid': TextStyle(color: theme.danger.text),

      'string': string,
      'code': string,
      'attribute': string,
      'property': TextStyle(
        color: theme.success.text,
        fontStyle: FontStyle.italic,
      ),

      'literal': name,
      'function': name,
      'tag': name,
      'interpolation': name,
      'heading': TextStyle(
        color: theme.accent.text,
        fontWeight: FontWeight.bold,
      ),

      'comment': comment,
      'comment.doc': TextStyle(
        color: theme.textFaint,
        fontWeight: FontWeight.bold,
      ),
      'quote': comment,
      'meta': TextStyle(color: theme.textMuted),

      'emphasis': const TextStyle(fontStyle: FontStyle.italic),
      'strong': const TextStyle(fontWeight: FontWeight.bold),
      'link': TextStyle(
        color: theme.info.text,
        decoration: TextDecoration.underline,
      ),

      'addition': TextStyle(color: theme.diffAddedSign),
      'deletion': TextStyle(color: theme.diffRemovedSign),
    },
  );
}
