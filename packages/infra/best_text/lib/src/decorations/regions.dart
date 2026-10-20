import 'package:best_text/src/core/change_set.dart';
import 'package:best_text/src/core/span.dart';
import 'package:best_text/src/decorations/decoration.dart';
import 'package:best_text/src/decorations/detection.dart';
import 'package:best_text/src/decorations/highlight_source.dart';
import 'package:val_highlight/val_highlight.dart';

/// A stretch of the text highlighted with its own detected grammar.
final class DetectionRegion {
  /// [source] highlights the slice at [span].
  DetectionRegion({required this.span, required this.source});

  /// Where the region sits in the text.
  Span span;

  /// The highlighter over the region's slice.
  final HighlightSource source;

  /// The grammar the region was detected as.
  Grammar get grammar => source.grammar;
}

/// Islands of unmarked code inside the text, each coloured with the
/// grammar the detector locked on.
///
/// Regions open over pasted text, follow every change set, grow as text is
/// typed inside them and vanish when deleted.
final class RegionSource {
  /// Opens regions detected by [detector], embedding fenced languages
  /// through [registry]; a region detected as [base] is not opened, since
  /// the base highlighter already paints it.
  RegionSource({
    required Detector detector,
    Grammar? base,
    LanguageRegistry? registry,
  }) : _detector = detector,
       _base = base,
       _registry = registry;

  final Detector _detector;
  final Grammar? _base;
  final LanguageRegistry? _registry;
  final List<DetectionRegion> _regions = [];

  /// The open regions, in text order.
  List<DetectionRegion> get regions => List.unmodifiable(_regions);

  /// Detects the slice of [text] at [span] and opens a region over it when
  /// it locks on a grammar other than the base.
  DetectionState open(Span span, String text) {
    final slice = text.substring(span.start, span.end);
    final state = _detector.detect(slice);
    if (state case Locked(:final grammar) when grammar != _base) {
      _regions
        ..add(
          DetectionRegion(
            span: span,
            source: HighlightSource(
              grammar: grammar,
              registry: _registry,
              text: slice,
              layer: HighlightLayer.region,
            ),
          ),
        )
        ..sort((left, right) => left.span.start.compareTo(right.span.start));
    }
    return state;
  }

  /// Moves every region through [changes] and re-highlights the ones whose
  /// slice of [text] changed; a region deleted whole closes.
  void mapThrough(ChangeSet changes, String text) {
    _regions.removeWhere((region) {
      region.span = region.span.map(changes);
      return region.span.isEmpty;
    });
    for (final region in _regions) {
      final slice = text.substring(region.span.start, region.span.end);
      if (slice != region.source.text) region.source.update(slice);
    }
  }

  /// Closes every region.
  void clear() => _regions.clear();

  /// The region marks overlapping [span], in text coordinates.
  Iterable<Decoration> decorationsIn(Span span) => [
    for (final region in _regions)
      if (region.span.intersect(span) case final within? when !within.isEmpty)
        for (final decoration in region.source.decorationsIn(
          Span(
            within.start - region.span.start,
            within.end - region.span.start,
          ),
        ))
          decoration.shift(region.span.start),
  ];
}
