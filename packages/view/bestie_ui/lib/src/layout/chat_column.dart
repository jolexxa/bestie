import 'dart:math' as math;

import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'chat_column.mapper.dart';

/// Where the chat's content column sits in its pane, and whether speaker
/// labels hang in the left margin or run in above and beside the content.
@model
@MappableClass()
final class ChatColumn with ChatColumnMappable {
  const ChatColumn({
    required this.contentLeft,
    required this.measure,
    required this.hanging,
    this.bleed = 0,
  });

  /// The first content cell.
  final int contentLeft;

  /// Cells the content gets.
  final int measure;

  /// Labels hang right-aligned in the left margin; otherwise they run in.
  final bool hanging;

  /// Cells a wide block may spill past each side of the content: the
  /// margins less the side padding when labels hang, none when they run in.
  final int bleed;

  /// The selection bar's column, [barInset] cells before the content.
  int get barColumn => contentLeft - barInset;

  /// One past the last cell of a hanging label.
  int get labelRight => contentLeft - speakerGap;

  /// One past the content's last cell.
  int get contentRight => contentLeft + measure;
}

/// Fits the chat column into a pane [width] cells wide.
ChatColumn chatColumn({
  required int width,
  required int sidePadding,
  required int labelWidth,
}) {
  final labelColumn = labelWidth + speakerGap;
  final hangingPadding = math.max(sidePadding, 1 + spinnerSlot + pillPadding);
  final hangingMeasure = math.min(
    measureMax,
    width - 2 * (hangingPadding + labelColumn),
  );
  if (hangingMeasure >= measureMin) {
    final contentLeft = (width - hangingMeasure) ~/ 2;
    return ChatColumn(
      contentLeft: contentLeft,
      measure: hangingMeasure,
      hanging: true,
      bleed: contentLeft - sidePadding,
    );
  }
  return ChatColumn(
    contentLeft: sidePadding + barInset,
    measure: math.max(
      0,
      math.min(measureMax, width - 2 * sidePadding - barInset),
    ),
    hanging: false,
  );
}
