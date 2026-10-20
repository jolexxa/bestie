import 'dart:math' as math;

import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/core/string_rules.dart';
import 'package:best_text/src/decorations/resolver.dart';
import 'package:best_text/src/decorations/token_state.dart';
import 'package:characters/characters.dart';
import 'package:meta/meta.dart';

/// A span of text drawn as [label] instead, [width] cells wide, moved
/// over as one unit.
@immutable
final class WidthOverride {
  /// Draws [span] as [label], which is [width] cells wide.
  const WidthOverride({
    required this.span,
    required this.label,
    required this.width,
  });

  /// The covered text.
  final Span span;

  /// What is drawn in the span's place.
  final String label;

  /// How many cells the label takes.
  final int width;

  @override
  bool operator ==(Object other) =>
      other is WidthOverride &&
      other.span == span &&
      other.label == label &&
      other.width == width;

  @override
  int get hashCode => Object.hash(span, label, width);

  @override
  String toString() => 'WidthOverride($span, "$label")';
}

/// The spans that are laid out at a width of their own: every chip, as
/// the pill it is drawn as.
@immutable
final class ChipMap {
  /// Overrides [overrides], which must not overlap and are kept in text
  /// order.
  factory ChipMap(Iterable<WidthOverride> overrides) => ChipMap._sorted(
    List<WidthOverride>.unmodifiable(
      List<WidthOverride>.of(overrides)..sort(_byStart),
    ),
  );

  const ChipMap._sorted(this.overrides);

  /// One pill per chip in [tokens]: the resolver's glyph, then the body
  /// cut in the middle when it is long, measured under [widthOf].
  factory ChipMap.fromTokens(TokenSource tokens, GraphemeWidth widthOf) =>
      ChipMap([
        for (final token in tokens.tokens)
          if (tokens.stateOf(token) case Chip())
            if (tokens.cache.lookup(token) case Resolved(:final glyph))
              _pill(token.span, glyph, token.body, widthOf),
      ]);

  /// No overrides at all.
  static const none = ChipMap._sorted([]);

  /// The most cells a pill's body may take before it is cut in the middle.
  static const bodyWidth = 24;

  /// The overrides, in text order.
  final List<WidthOverride> overrides;

  static int _byStart(WidthOverride left, WidthOverride right) =>
      left.span.start.compareTo(right.span.start);

  /// The override starting at or after [offset], if any.
  WidthOverride? firstFrom(int offset) {
    final index = _indexFrom(offset);
    return index < overrides.length ? overrides[index] : null;
  }

  /// The overrides inside `[start, end)` of the text, moved so [start]
  /// is offset zero.
  ChipMap slice(int start, int end) {
    final inside = <WidthOverride>[];
    for (var index = _indexFrom(start); index < overrides.length; index++) {
      final override = overrides[index];
      if (override.span.end > end) break;
      inside.add(
        WidthOverride(
          span: Span(override.span.start - start, override.span.end - start),
          label: override.label,
          width: override.width,
        ),
      );
    }
    return ChipMap._sorted(List.unmodifiable(inside));
  }

  /// The index of the first override starting at or after [offset].
  int _indexFrom(int offset) {
    var low = 0;
    var high = overrides.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (overrides[middle].span.start < offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  static WidthOverride _pill(
    Span span,
    String glyph,
    String body,
    GraphemeWidth widthOf,
  ) {
    final shown = cellWidth(body, widthOf) > bodyWidth
        ? _cutMiddle(body, widthOf)
        : body;
    final label = glyph.isEmpty ? ' $shown ' : ' $glyph $shown ';
    return WidthOverride(
      span: span,
      label: label,
      width: cellWidth(label, widthOf),
    );
  }

  /// [body] with its middle replaced by an ellipsis so it fits
  /// [bodyWidth] cells.
  static String _cutMiddle(String body, GraphemeWidth widthOf) {
    final graphemes = body.characters.toList();
    const budget = bodyWidth - 1;
    final head = StringBuffer();
    final tail = <String>[];
    var used = 0;
    var front = 0;
    var back = graphemes.length - 1;
    while (front <= back) {
      final next = graphemes[front];
      if (used + widthOf(next) > budget) break;
      head.write(next);
      used += widthOf(next);
      front++;
      if (front > back) break;
      final last = graphemes[back];
      if (used + widthOf(last) > budget) break;
      tail.add(last);
      used += widthOf(last);
      back--;
    }
    return '$head…${tail.reversed.join()}';
  }

  @override
  bool operator ==(Object other) =>
      other is ChipMap &&
      other.overrides.length == overrides.length &&
      Iterable.generate(
        overrides.length,
        (index) => other.overrides[index] == overrides[index],
      ).every((same) => same);

  @override
  int get hashCode => Object.hashAll(overrides);

  @override
  String toString() => 'ChipMap($overrides)';
}

/// One thing on a row: a grapheme, or a pill standing in for a span.
@immutable
sealed class DisplayUnit {
  /// [text] drawn for `[start, end)` of the text, [width] cells wide.
  const DisplayUnit({
    required this.start,
    required this.end,
    required this.text,
    required this.width,
  });

  /// Where the unit's text starts.
  final int start;

  /// Where the unit's text ends, exclusive.
  final int end;

  /// What is drawn: the grapheme itself, or a pill's label.
  final String text;

  /// How many cells the unit takes.
  final int width;

  /// How many code units the unit covers.
  int get length => end - start;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is DisplayUnit &&
      other.start == start &&
      other.end == end &&
      other.text == text &&
      other.width == width;

  @override
  int get hashCode => Object.hash(runtimeType, start, end, text, width);

  @override
  String toString() => 'DisplayUnit($start..$end "$text" w$width)';
}

/// One grapheme of the text, drawn as itself.
final class GraphemeUnit extends DisplayUnit {
  /// The grapheme [text] at [start].
  const GraphemeUnit({
    required super.start,
    required super.end,
    required super.text,
    required super.width,
  });
}

/// A pill drawn in place of a span, never broken across rows.
final class PillUnit extends DisplayUnit {
  /// The pill [text] standing for `[start, end)`.
  const PillUnit({
    required super.start,
    required super.end,
    required super.text,
    required super.width,
  });
}

/// The units of `[start, end)` of [text]: graphemes, except where [chips]
/// overrides a span, which is one unit of the pill's width. An override
/// cut by [end] is shown as its text.
Iterable<DisplayUnit> displayUnits(
  String text,
  int start,
  int end,
  ChipMap chips,
  GraphemeWidth widthOf,
) sync* {
  var offset = start;
  while (offset < end) {
    final next = chips.firstFrom(offset);
    if (next != null && next.span.start == offset && next.span.end <= end) {
      yield PillUnit(
        start: offset,
        end: next.span.end,
        text: next.label,
        width: next.width,
      );
      offset = next.span.end;
      continue;
    }
    final stop = next == null || next.span.start == offset
        ? end
        : math.min(next.span.start, end);
    for (final grapheme in text.substring(offset, stop).characters) {
      yield GraphemeUnit(
        start: offset,
        end: offset + grapheme.length,
        text: grapheme,
        width: widthOf(grapheme),
      );
      offset += grapheme.length;
    }
  }
}
