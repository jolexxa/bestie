import 'dart:math' as math;

import 'package:bestie_ui/src/layout/breakpoints.dart';
import 'package:bestie_ui/src/layout/drop_order.dart';
import 'package:bestie_ui/src/layout/layout_tokens.dart';
import 'package:bestie_ui/src/layout/size_class.dart';

/// The rows of the chat screen, top to bottom. All but the top bar belong to
/// the chat pane; the workspace takes everything under the top bar.
enum ScreenPart {
  topBar,
  topGap,
  timeline,
  queue,
  inputGap,
  input,
  zoneGap,
  zoneHeader,
  zone,
  statusGap,
  statusBar,
}

/// What the chat screen gives up, in order, when the terminal is short.
const List<DropStep<ScreenPart>> screenRowSteps = [
  DropStep.shrink(ScreenPart.zone, to: 1),
  DropStep.shrink(ScreenPart.queue, to: 1),
  DropStep.shrink(ScreenPart.input, to: 1),
  DropStep.shrink(ScreenPart.statusBar, to: statusBarRows),
  DropStep.shrink(ScreenPart.topBar, to: topBarRows),
  DropStep.remove(ScreenPart.topGap),
  DropStep.remove(ScreenPart.inputGap),
  DropStep.remove(ScreenPart.zoneGap),
  DropStep.remove(ScreenPart.statusGap),
  DropStep.remove(ScreenPart.zone),
  DropStep.remove(ScreenPart.queue),
  DropStep.remove(ScreenPart.topBar),
  DropStep.remove(ScreenPart.zoneHeader),
  DropStep.shrink(ScreenPart.timeline, to: 0),
  DropStep.remove(ScreenPart.statusBar),
  DropStep.remove(ScreenPart.timeline),
];

/// The chat screen's stack for [sizeClass]. The zone and the queue take the
/// rows their content needs, [zoneRows] and [queueRows], up to the height's
/// cap, and are left out at zero; the top bar takes [topBar] rows, its tabs
/// wrapped.
DropOrder<ScreenPart> screenRowsOrder(
  SizeClass sizeClass, {
  int topBar = topBarRows,
  int zoneRows = 0,
  int queueRows = 0,
  bool statusBar = false,
}) {
  final height = sizeClass.height;
  return DropOrder(
    parts: [
      DropPart(ScreenPart.topBar, ideal: topBar),
      const DropPart(ScreenPart.topGap, ideal: 1),
      const DropPart(ScreenPart.timeline, ideal: timelineMin, min: timelineMin),
      if (queueRows > 0)
        DropPart(ScreenPart.queue, ideal: math.min(queueRows, height.zoneRows)),
      const DropPart(ScreenPart.inputGap, ideal: 1),
      DropPart(ScreenPart.input, ideal: height.inputRows),
      if (zoneRows > 0) ...[
        const DropPart(ScreenPart.zoneGap, ideal: 1),
        const DropPart(ScreenPart.zoneHeader, ideal: trayHeaderRows),
        DropPart(ScreenPart.zone, ideal: math.min(zoneRows, height.zoneRows)),
      ],
      if (height == HeightClass.regular)
        const DropPart(ScreenPart.statusGap, ideal: 1),
      if (statusBar)
        DropPart(
          ScreenPart.statusBar,
          ideal: sizeClass.width == WidthClass.xs
              ? statusBarRowsXs
              : statusBarRows,
        ),
    ],
    steps: screenRowSteps,
  );
}

/// Rows outside the timeline on the chat screen with the zone and the queue
/// both showing at full height, at a one-row status bar.
int chromeRows(HeightClass heightClass) =>
    screenRowsOrder(
          SizeClass(width: WidthClass.s, height: heightClass),
          zoneRows: heightClass.zoneRows,
          queueRows: heightClass.zoneRows,
          statusBar: true,
        ).parts
        .where((part) => part.key != ScreenPart.timeline)
        .fold(
          0,
          (sum, part) => sum + part.ideal,
        );
