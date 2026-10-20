import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

String _flatten(InlineSpan span) {
  final buffer = StringBuffer();
  span.computeToPlainText(buffer);
  return buffer.toString();
}

Iterable<TextSpan> _walk(InlineSpan span) sync* {
  if (span is TextSpan) {
    yield span;
    for (final child in span.children ?? const <InlineSpan>[]) {
      yield* _walk(child);
    }
  }
}

bool _isColored(InlineSpan span) =>
    _walk(span).any((leaf) => leaf.style?.color != null);

const _untaggedDart = '''
import 'dart:async';

Future<void> main() async {
  final values = <String, int>{'answer': 42};
  await Future<void>.delayed(const Duration(milliseconds: 1));
  print(values['answer']);
}
''';

void main() {
  group('MarkdownBuilders', () {
    test('defaults() routes non-diff languages through highlightSpan', () {
      final builders = MarkdownBuilders.defaults();
      final span = builders.codeBlock!(
        'final x = 1;',
        'dart',
        streaming: false,
      );
      expect(_flatten(span), 'final x = 1;');
    });

    test('defaults() routes lang == "diff" through diffSpan', () {
      const diff = '''
--- a/x
+++ b/x
@@ -1,1 +1,1 @@
-a
+b
''';
      final builders = MarkdownBuilders.defaults();
      final span = builders.codeBlock!(diff, 'diff', streaming: false);
      final text = _flatten(span);
      // diffSpan emits the file header + signed lines; highlightSpan would
      // emit the raw input. Header is the cheapest discriminator.
      expect(text, contains('── x'));
    });

    test('defaults() case-insensitive on lang', () {
      const diff = '''
--- a/x
+++ b/x
@@ -1,1 +1,1 @@
-a
+b
''';
      final builders = MarkdownBuilders.defaults();
      final span = builders.codeBlock!(diff, 'DIFF', streaming: false);
      expect(_flatten(span), contains('── x'));
    });

    test('defaults() with a null language falls through to highlightSpan', () {
      final builders = MarkdownBuilders.defaults();
      final span = builders.codeBlock!(
        'arbitrary content',
        null,
        streaming: false,
      );
      expect(_flatten(span), 'arbitrary content');
    });

    test('defaults() leaves an untagged fence plain until it locks', () {
      clearHighlightCache();
      final builders = MarkdownBuilders.defaults();
      final early = builders.codeBlock!(
        _untaggedDart.substring(0, _untaggedDart.indexOf('\n') + 1),
        null,
        streaming: true,
      );
      expect(_isColored(early), isFalse);
      final locked = builders.codeBlock!(_untaggedDart, null, streaming: true);
      expect(_flatten(locked), _untaggedDart);
      expect(_isColored(locked), isTrue);
    });

    test('defaults() detects an untagged fence once it has settled', () {
      clearHighlightCache();
      final builders = MarkdownBuilders.defaults();
      final span = builders.codeBlock!(_untaggedDart, null, streaming: false);
      expect(_isColored(span), isTrue);
    });

    test('defaults() highlights a tagged fence even while it streams', () {
      clearHighlightCache();
      final builders = MarkdownBuilders.defaults();
      final span = builders.codeBlock!(_untaggedDart, 'dart', streaming: true);
      expect(_isColored(span), isTrue);
    });

    test('constructor accepts explicit hooks', () {
      InlineSpan myCodeBlock(
        String code,
        String? lang, {
        required bool streaming,
      }) => TextSpan(text: 'BLOCK<$code:$lang:$streaming>');
      InlineSpan myInline(String code) => TextSpan(text: 'INLINE<$code>');
      final builders = MarkdownBuilders(
        codeBlock: myCodeBlock,
        inlineCode: myInline,
      );
      expect(
        _flatten(builders.codeBlock!('foo', 'bar', streaming: true)),
        'BLOCK<foo:bar:true>',
      );
      expect(_flatten(builders.inlineCode!('baz')), 'INLINE<baz>');
    });

    test('defaults() leaves inlineCode null when theme has no background', () {
      final builders = MarkdownBuilders.defaults();
      expect(builders.inlineCode, isNull);
    });

    test('defaults() registers an inlineCode builder when bg is set', () {
      const bg = Color.fromRGB(30, 31, 41);
      const theme = HighlightTheme(styles: {}, background: bg);
      final builders = MarkdownBuilders.defaults(theme: theme);
      final span = builders.inlineCode!('foo') as TextSpan;
      expect(span.style?.backgroundColor, bg);
      expect(span.style?.fontWeight, FontWeight.bold);
      expect(span.text, 'foo');
    });

    test('defaults() inlineCode pins color to theme.fallback.color', () {
      // Without pinning, inline `code` would inherit the surrounding
      // paragraph's color (e.g. messageColor) instead of a code-appropriate
      // fg. This lock-in test guards against that regression.
      const bg = Color.fromRGB(30, 31, 41);
      const fg = Color.fromRGB(220, 220, 220);
      const theme = HighlightTheme(
        styles: {},
        fallback: TextStyle(color: fg),
        background: bg,
      );
      final builders = MarkdownBuilders.defaults(theme: theme);
      final span = builders.inlineCode!('foo') as TextSpan;
      expect(span.style?.color, fg);
      expect(span.style?.backgroundColor, bg);
    });
  });
}
