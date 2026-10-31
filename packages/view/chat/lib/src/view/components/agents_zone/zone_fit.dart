import 'dart:math' as math;

import 'package:bestie_ui/bestie_ui.dart';
import 'package:intentions/intentions.dart';

/// How the agents & jobs zone sits under the chat column: its span, and
/// whether its trays stand side by side.
@model
sealed class ZoneFit {
  /// Fits the zone under [column] in a pane [paneWidth] cells wide, kept
  /// [sidePadding] from either edge.
  factory ZoneFit.of({
    required ChatColumn column,
    required int paneWidth,
    required int sidePadding,
  }) {
    final room = math.max(0, paneWidth - 2 * sidePadding);
    final width = math.min(
      math.min(column.measure + zoneOverhang, zoneMax),
      room,
    );
    final centered = column.contentLeft + (column.measure - width) ~/ 2;
    final left = centered.clamp(sidePadding, sidePadding + room - width);
    if (width < twoTraysMin) return OneTray._(left: left, width: width);
    final agentsWidth = ((width - labelGap) * agentsShare).floor();
    return TwoTrays._(left: left, width: width, agentsWidth: agentsWidth);
  }

  const ZoneFit._({required this.left, required this.width});

  /// The zone's first cell in the pane.
  final int left;

  /// Cells the zone spans.
  final int width;
}

/// The Agents and Jobs trays side by side, [labelGap] apart.
@model
final class TwoTrays extends ZoneFit {
  const TwoTrays._({
    required super.left,
    required super.width,
    required this.agentsWidth,
  }) : super._();

  final int agentsWidth;

  /// The Jobs tray's first cell, from the zone's left.
  int get jobsLeft => agentsWidth + labelGap;

  int get jobsWidth => width - jobsLeft;
}

/// One tray at a time: the agents, or one agent's jobs drilled into.
@model
final class OneTray extends ZoneFit {
  const OneTray._({required super.left, required super.width}) : super._();
}
