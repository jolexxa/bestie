/// English speech preparation for Markdown.
library;

import 'package:markdown/markdown.dart' as md;
import 'package:spoken_text/src/numbers.dart';
import 'package:spoken_text/src/paths.dart';

/// Reads prose, link captions and inline code. A fenced code block alone
/// produces an empty string so the caller can skip synthesis.
String spokenText(String markdown) {
  // Markdown treats a bare answer like "42." as an empty list.
  if (_numericAnswer.hasMatch(markdown)) return speakNumbers(markdown.trim());
  final document = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  final text = document.parse(markdown).map(_read).join();
  final speech = StringBuffer();
  var separator = '';
  for (final block in text.split('\n')) {
    final line = block.trim();
    if (line.isEmpty) continue;
    speech
      ..write(separator)
      ..write(line);
    separator = _punctuated.hasMatch(line) ? ' ' : '. ';
  }
  final paths = speakPaths(
    speech.toString(),
  ).replaceAll('/', ' slash ').replaceAll(r'\', ' backslash ');
  return speakNumbers(paths).replaceAll(_spaces, ' ').trim();
}

final _numericAnswer = RegExp(r'^\s*\d+\.\s*$');
final _spaces = RegExp(r'\s+');
final _punctuated = RegExp(r'[.!?;:…]$');
const _blocks = {'p', 'li', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'th', 'td'};

String _read(md.Node node) {
  if (node is! md.Element) {
    return node.textContent
        .replaceAll('\n', ' ')
        .replaceAllMapped(
          _token,
          (word) => _word(word[0]!),
        );
  }
  switch (node.tag) {
    case 'pre':
      return '';
    case 'br':
      return '\n';
    case 'img':
      return node.attributes['alt'] ?? '';
    case 'code':
      return inlinePath(node.textContent).replaceAllMapped(
        _token,
        (word) => _word(word[0]!, code: true),
      );
  }
  final text = node.children?.map(_read).join() ?? '';
  return _blocks.contains(node.tag) ? '\n$text\n' : text;
}

final _token = RegExp(r'\S+');
final _url = RegExp(r'^(?:https?://|www\.)', caseSensitive: false);
final _extension = RegExp(r'\.(?=[a-zA-Z])');
final _location = RegExp(r'(\.[a-zA-Z][a-zA-Z0-9]*):(\d+)(?::(\d+))?$');

String _word(String text, {bool code = false}) {
  if (_url.hasMatch(text)) return 'link';
  if (!code || text.contains('/') || text.contains(r'\')) return text;
  return text
      .replaceAllMapped(_location, (match) {
        final column = match[3];
        return [
          match[1]!,
          'line ${match[2]}',
          if (column != null) 'column $column',
        ].join(', ');
      })
      .replaceAll('_', ' ')
      .replaceAll(_extension, ' ');
}
