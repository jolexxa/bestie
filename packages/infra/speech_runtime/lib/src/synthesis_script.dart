final _word = RegExp(r'\S+');
final _end = RegExp(r'''[.!?…]["')\]”’]*$''');
final _clause = RegExp(r'''[,;:—]["')\]”’]*$''');
final _abbreviation = RegExp(
  r'^(?:dr|mr|mrs|ms|prof|e\.g|i\.e|[a-z]|(?:[a-z]\.)+[a-z])\.$',
  caseSensitive: false,
);

/// Feed complete sentences to the synthesizer. Prefer a clause boundary in
/// longer passages and limit runs of unpunctuated text to 24 words.
Iterable<String> synthesisScript(String text) sync* {
  const limit = 24;
  final words = <String>[];
  for (final match in _word.allMatches(text)) {
    if (words.length == limit) {
      final clause = words.lastIndexWhere(_clause.hasMatch) + 1;
      final count = clause >= limit ~/ 2 ? clause : limit;
      yield words.take(count).join(' ');
      words.removeRange(0, count);
    }
    final word = match[0]!;
    words.add(word);
    if (_end.hasMatch(word) && !_abbreviation.hasMatch(word)) {
      yield words.join(' ');
      words.clear();
    }
  }
  if (words.isNotEmpty) yield words.join(' ');
}
