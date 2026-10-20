import 'dart:math' as math;

import 'package:lru_cache/lru_cache.dart';
import 'package:markdown_highlighted/src/internal/engine.dart';
import 'package:markdown_highlighted/src/theme/highlight_theme.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';
import 'package:pl_detection/pl_detection.dart';
import 'package:val_highlight/languages/plaintext.dart';
import 'package:val_highlight/val_highlight.dart';

/// A block of source code, highlighted as [highlightSpan] would.
class SyntaxHighlight extends StatelessComponent {
  /// Creates a syntax-highlighted code block.
  const SyntaxHighlight(
    this.code, {
    super.key,
    this.language,
    this.theme = HighlightTheme.dracula,
    this.streaming = false,
  });

  /// The source code to render.
  final String code;

  /// A grammar name or alias such as `dart`, `rust` or `sh`; null or
  /// unknown leaves the choice to the detector.
  final String? language;

  /// Scope → style map.
  final HighlightTheme theme;

  /// Whether [code] is still being written.
  final bool streaming;

  @override
  Component build(BuildContext context) {
    return RichText(
      text: highlightSpan(
        code: code,
        language: language,
        theme: theme,
        streaming: streaming,
      ),
    );
  }
}

/// [code] highlighted as an [InlineSpan], for embedding in a larger tree.
///
/// [language] is a grammar name or alias. When it names nothing, the
/// detector chooses: the grammar it settles on, or, while [streaming], only
/// one it has locked on, so a bare fence colours a few lines in and keeps
/// that colour as the rest arrives. Results are memoized by code, language,
/// streaming and the identity of [theme].
InlineSpan highlightSpan({
  required String code,
  String? language,
  HighlightTheme theme = HighlightTheme.dracula,
  bool streaming = false,
}) {
  final key = _CacheKey(
    code: code,
    language: language,
    streaming: streaming,
    theme: theme,
  );
  final cached = _cache.take(key);
  if (cached != null) return cached;

  final result = highlighter.highlight(
    code,
    language: _grammarFor(code, language, streaming: streaming),
  );
  final span = TextSpan(
    style: _wrapperStyle(theme),
    children: _spansIn(
      result,
      _stackStyles(result.scopes, theme),
      0,
      code.length,
    ),
  );
  _cache.put(key, span);
  return span;
}

/// [code] highlighted once, one span per line, so a scope that spans lines
/// keeps its colour on every one of them. A final newline ends the last
/// line rather than starting an empty one, and empty code has no lines.
List<InlineSpan> highlightLines({
  required String code,
  String? language,
  HighlightTheme theme = HighlightTheme.dracula,
}) {
  final key = _CacheKey(
    code: code,
    language: language,
    streaming: false,
    theme: theme,
  );
  final cached = _lines.take(key);
  if (cached != null) return cached;

  final result = highlighter.highlight(
    code,
    language: _grammarFor(code, language, streaming: false),
  );
  final styles = _stackStyles(result.scopes, theme);
  final count = code.isEmpty
      ? 0
      : code.endsWith('\n')
      ? result.lineCount - 1
      : result.lineCount;
  final lines = List<InlineSpan>.unmodifiable([
    for (var line = 0; line < count; line++)
      TextSpan(
        style: _wrapperStyle(theme),
        children: _spansIn(
          result,
          styles,
          result.lineStart(line),
          result.lineEnd(line),
        ),
      ),
  ]);
  _lines.put(key, lines);
  return lines;
}

Grammar _grammarFor(String code, String? language, {required bool streaming}) {
  final named = language == null ? null : languages.lookup(language);
  if (named != null) return named;
  return switch (streaming ? detector.scan(code) : detector.detect(code)) {
    Locked(:final grammar) => grammar,
    _ => plainTextLanguage,
  };
}

/// The theme's fallback under its background, or null when it has neither.
TextStyle? _wrapperStyle(HighlightTheme theme) {
  final fb = theme.fallback;
  final bg = theme.background;
  if (fb == null && bg == null) return null;
  if (fb == null) return TextStyle(backgroundColor: bg);
  if (bg == null) return fb;
  return fb.copyWith(backgroundColor: bg);
}

/// Forgets every memoized span.
@visibleForTesting
void clearHighlightCache() {
  _cache.clear();
  _lines.clear();
}

/// How many spans are memoized.
@visibleForTesting
int get highlightCacheSize => _cache.length;

final _cache = LruCache<_CacheKey, InlineSpan>(capacity: 256);
final _lines = LruCache<_CacheKey, List<InlineSpan>>(capacity: 32);

@immutable
class _CacheKey {
  const _CacheKey({
    required this.code,
    required this.language,
    required this.streaming,
    required this.theme,
  });

  final String code;
  final String? language;
  final bool streaming;
  final HighlightTheme theme;

  @override
  bool operator ==(Object other) =>
      other is _CacheKey &&
      other.code == code &&
      other.language == language &&
      other.streaming == streaming &&
      identical(other.theme, theme);

  @override
  int get hashCode =>
      Object.hash(code, language, streaming, identityHashCode(theme));
}

/// One span per run of tokens on the same scope stack within
/// `[start, end)`.
List<InlineSpan> _spansIn(
  HighlightResult result,
  List<TextStyle?> styles,
  int start,
  int end,
) {
  final spans = <InlineSpan>[];
  var runStart = start;
  for (var index = result.tokenAt(start); index < result.tokenCount; index++) {
    if (result.tokenStart(index) >= end) break;
    final stack = result.tokenStack(index);
    final next = index + 1;
    if (next < result.tokenCount &&
        result.tokenStart(next) < end &&
        result.tokenStack(next) == stack) {
      continue;
    }
    final runEnd = math.min(result.tokenEnd(index), end);
    spans.add(
      TextSpan(
        text: result.code.substring(runStart, runEnd),
        style: styles[stack],
      ),
    );
    runStart = runEnd;
  }
  return spans;
}

/// The style of every scope stack: its own scope's laid over its parent's.
List<TextStyle?> _stackStyles(ScopeTable scopes, HighlightTheme theme) {
  final styles = List<TextStyle?>.filled(scopes.stackCount, null);
  for (var stack = 1; stack < scopes.stackCount; stack++) {
    final inherited = styles[scopes.parentOf(stack)];
    final own = _scopeStyle(theme, scopes.scopeOf(stack)!);
    styles[stack] = inherited == null ? own : inherited.merge(own);
  }
  return styles;
}

/// The theme's style for [scope] or the broadest dotted prefix it has.
TextStyle? _scopeStyle(HighlightTheme theme, String scope) {
  var key = scope;
  while (true) {
    final style = theme.styles[key];
    if (style != null) return style;
    final dot = key.lastIndexOf('.');
    if (dot < 0) return null;
    key = key.substring(0, dot);
  }
}
