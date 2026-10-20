import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/history.dart';
import 'package:best_text/src/core/selection.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:meta/meta.dart';

/// Which highlighter a highlight mark came from.
enum HighlightLayer {
  /// The grammar running over the whole text.
  base,

  /// A detected region's own grammar, painted over the base.
  region,
}

/// What a decoration means for the text it covers.
@immutable
sealed class DecorationKind {
  const DecorationKind();

  /// Higher wins where kinds overlap.
  int get priority;
}

/// A syntax scope from a highlighter.
@immutable
final class HighlightMark extends DecorationKind {
  /// Marks text as [scope] from [layer].
  const HighlightMark(this.scope, {this.layer = HighlightLayer.base});

  /// The innermost scope the highlighter gave the text.
  final String scope;

  /// Which highlighter produced the mark.
  final HighlightLayer layer;

  @override
  int get priority => layer.index;

  @override
  bool operator ==(Object other) =>
      other is HighlightMark && other.scope == scope && other.layer == layer;

  @override
  int get hashCode => Object.hash(scope, layer);

  @override
  String toString() => 'HighlightMark($scope, ${layer.name})';
}

/// A sigil token in its display state.
@immutable
final class TokenMark extends DecorationKind {
  /// Marks a token shown as [state].
  const TokenMark(this.state);

  /// How the token is shown.
  final TokenState state;

  @override
  int get priority => 2;

  @override
  bool operator ==(Object other) => other is TokenMark && other.state == state;

  @override
  int get hashCode => state.hashCode;

  @override
  String toString() => 'TokenMark($state)';
}

/// Text another actor has selected.
@immutable
final class RemoteMark extends DecorationKind {
  /// Marks text as selected by [actor].
  const RemoteMark(this.actor);

  /// Whose selection it is.
  final Actor actor;

  @override
  int get priority => 3;

  @override
  bool operator ==(Object other) => other is RemoteMark && other.actor == actor;

  @override
  int get hashCode => actor.hashCode;

  @override
  String toString() => 'RemoteMark($actor)';
}

/// Selected text.
@immutable
final class SelectionMark extends DecorationKind {
  /// Marks text as selected.
  const SelectionMark();

  @override
  int get priority => 4;

  @override
  bool operator ==(Object other) => other is SelectionMark;

  @override
  int get hashCode => (SelectionMark).hashCode;

  @override
  String toString() => 'SelectionMark()';
}

/// A [kind] over a [span] of the text.
@immutable
final class Decoration {
  /// Gives [span] the meaning [kind].
  const Decoration(this.span, this.kind);

  /// The covered offsets.
  final Span span;

  /// What the span means.
  final DecorationKind kind;

  /// The same decoration moved by [offset] code units.
  Decoration shift(int offset) =>
      Decoration(Span(span.start + offset, span.end + offset), kind);

  @override
  bool operator ==(Object other) =>
      other is Decoration && other.span == span && other.kind == kind;

  @override
  int get hashCode => Object.hash(span, kind);

  @override
  String toString() => 'Decoration($span, $kind)';
}

/// A stretch of text and every kind that covers all of it, lowest priority
/// first.
@immutable
final class DecorationRun {
  /// [kinds] over [span], ordered by priority.
  const DecorationRun(this.span, this.kinds);

  /// The covered offsets.
  final Span span;

  /// The kinds covering the whole span, lowest priority first.
  final List<DecorationKind> kinds;

  @override
  bool operator ==(Object other) =>
      other is DecorationRun &&
      other.span == span &&
      other.kinds.length == kinds.length &&
      Iterable.generate(
        kinds.length,
        (index) => other.kinds[index] == kinds[index],
      ).every((same) => same);

  @override
  int get hashCode => Object.hash(span, Object.hashAll(kinds));

  @override
  String toString() => 'DecorationRun($span, $kinds)';
}

/// Yields the decorations overlapping a span, clipped to it or not.
typedef DecorationSource = Iterable<Decoration> Function(Span span);

/// Reads every source in [sources] as one.
DecorationSource composeSources(List<DecorationSource> sources) =>
    (span) => sources.expand((source) => source(span));

/// Decorates nothing.
Iterable<Decoration> noDecorations(Span span) => const [];

/// Marks every non-empty range of [selection].
DecorationSource selectionSource(Selection selection) =>
    (span) => [
      for (final range in selection.ranges)
        if (!range.isCollapsed && Span(range.start, range.end).overlaps(span))
          Decoration(Span(range.start, range.end), const SelectionMark()),
    ];

/// Splits [decorations] into runs where the set of covering kinds is
/// constant, dropping empty spans and keeping only runs inside [within].
List<DecorationRun> mergeDecorations(
  Iterable<Decoration> decorations,
  Span within,
) {
  final clipped = [
    for (final decoration in decorations)
      if (decoration.span.intersect(within) case final span? when !span.isEmpty)
        Decoration(span, decoration.kind),
  ];
  final edges = {
    for (final decoration in clipped) ...[
      decoration.span.start,
      decoration.span.end,
    ],
  }.toList()..sort();
  final runs = <DecorationRun>[];
  for (var index = 0; index + 1 < edges.length; index++) {
    final span = Span(edges[index], edges[index + 1]);
    final kinds = [
      for (final decoration in clipped)
        if (decoration.span.start <= span.start &&
            decoration.span.end >= span.end)
          decoration.kind,
    ]..sort((left, right) => left.priority.compareTo(right.priority));
    if (kinds.isNotEmpty) runs.add(DecorationRun(span, kinds));
  }
  return runs;
}

/// [decorations] moved through [changes], without the ones that collapsed.
List<Decoration> mapDecorations(
  Iterable<Decoration> decorations,
  ChangeSet changes,
) => [
  for (final decoration in decorations)
    if (decoration.span.map(changes) case final span when !span.isEmpty)
      Decoration(span, decoration.kind),
];
