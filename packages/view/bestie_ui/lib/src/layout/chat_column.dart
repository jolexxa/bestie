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
  });

  /// The first content cell.
  final int contentLeft;

  /// Cells the content gets.
  final int measure;

  /// Labels hang right-aligned in the left margin; otherwise they run in.
  final bool hanging;

  /// The selection bar's column, one cell before the content.
  int get barColumn => contentLeft - 2;

  /// One past the last cell of a hanging label.
  int get labelRight => contentLeft - labelGap;

  /// One past the content's last cell.
  int get contentRight => contentLeft + measure;
}

/// Fits the chat column into a pane [width] cells wide.
ChatColumn chatColumn({
  required int width,
  required int sidePadding,
  required int labelWidth,
}) {
  final labelColumn = spinnerSlot + labelWidth + labelGap;
  final hangingMeasure = math.min(
    measureMax,
    width - 2 * (sidePadding + labelColumn),
  );
  if (hangingMeasure >= measureMin) {
    return ChatColumn(
      contentLeft: (width - hangingMeasure) ~/ 2,
      measure: hangingMeasure,
      hanging: true,
    );
  }
  return ChatColumn(
    contentLeft: sidePadding,
    measure: math.max(0, math.min(measureMax, width - 2 * sidePadding)),
    hanging: false,
  );
}
