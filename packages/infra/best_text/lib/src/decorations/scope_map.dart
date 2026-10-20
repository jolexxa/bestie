/// The highlighter's scopes whose names differ from the theme's.
const Map<String, String> _themeScopes = {
  'comment.doc': 'doctag',
  'string.escape': 'string',
  'interpolation': 'template-variable',
  'type.builtin': 'built_in',
  'function': 'title.function',
  'property': 'attr',
  'attribute': 'attr',
  'heading': 'section',
  'code': 'meta.string',
  'invalid': 'deletion',
};

/// The theme scope that styles the highlighter scope [scope].
String themeScopeFor(String scope) => _themeScopes[scope] ?? scope;
