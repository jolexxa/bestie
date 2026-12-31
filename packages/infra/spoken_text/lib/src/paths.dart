final _separator = RegExp(r'[/\\]');
final _delimiters = RegExp('[._-]+');
const _rootPattern = r'(?:[a-zA-Z]:|~|\.\.?)?[/\\]';
const _letters = r'\p{L}\p{M}\p{N}_';
final _root = RegExp('^$_rootPattern');
final _inlineFile = RegExp(
  '^$_rootPattern'
  '[$_letters .~@+/\\\\-]+'
  r'\.[a-zA-Z][a-zA-Z0-9]*(?::\d+(?::\d+)?)?$',
  unicode: true,
);
final _reference = RegExp(
  r'''(?<![^\s("'‘“\[])'''
  '(?<path>(?:[a-zA-Z]:)?(?:[$_letters.~@+-]*[/\\\\])+'
  '[$_letters.@+-]*[$_letters+-])'
  r'(?::(?<line>\d+)(?::(?<column>\d+))?)?'
  r'''(?=$|[\s.,;!?)"’”'\]])''',
  unicode: true,
);

/// A code span can delimit a single file with spaces in its name. Keep it
/// together using the same word separator as an underscored file name.
String inlinePath(String code) =>
    _inlineFile.hasMatch(code) ? code.replaceAll(' ', '_') : code;

/// Use the shortest distinguishing name for each file in this reply.
/// Repeated mentions of the same file at different lines share a name.
String speakPaths(String text) {
  final paths = <String, List<String>>{};
  for (final reference in _reference.allMatches(text)) {
    final path = reference.namedGroup('path')!;
    final parts = path.split(_separator);
    if (!parts.last.contains('.') &&
        !_root.hasMatch(path) &&
        reference.namedGroup('line') == null) {
      continue;
    }
    paths[path] = parts.reversed.toList();
  }
  final names = <String, String>{};
  for (final path in paths.entries) {
    final parts = path.value;
    var depth = 1;
    while (depth < parts.length &&
        paths.values.any((other) => _sharesName(parts, other, depth))) {
      depth++;
    }
    final parents = parts.sublist(1, depth).reversed.map(_directory);
    final name = [
      parts.first,
      if (parents.isNotEmpty) parents.join(' '),
    ].join(' in ');
    names[path.key] = name.replaceAll(_delimiters, ' ').trim();
  }
  return text.replaceAllMapped(_reference, (match) {
    final reference = match as RegExpMatch;
    final name = names[reference.namedGroup('path')];
    if (name == null) return match[0]!;
    final line = reference.namedGroup('line');
    final column = reference.namedGroup('column');
    return [
      name,
      if (line != null) 'line $line',
      if (column != null) 'column $column',
    ].join(', ');
  });
}

String _directory(String part) => switch (part) {
  '.' => 'current folder',
  '..' => 'parent folder',
  '~' => 'home',
  '' => 'root',
  _ => part,
};

bool _sharesName(List<String> parts, List<String> other, int depth) {
  if (identical(parts, other) || other.length < depth) return false;
  for (var i = 0; i < depth; i++) {
    if (parts[i] != other[i]) return false;
  }
  return true;
}
