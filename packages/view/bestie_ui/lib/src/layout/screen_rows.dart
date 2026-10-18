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

/// The chat screen's stack for [sizeClass].
DropOrder<ScreenPart> screenRowsOrder(
  SizeClass sizeClass, {
  bool zone = false,
  bool queue = false,
  bool statusBar = false,
}) {
  final height = sizeClass.height;
  return DropOrder(
    parts: [
      const DropPart(ScreenPart.topBar, ideal: topBarRows),
      const DropPart(ScreenPart.topGap, ideal: 1),
      const DropPart(ScreenPart.timeline, ideal: timelineMin, min: timelineMin),
      if (queue) DropPart(ScreenPart.queue, ideal: height.zoneRows),
      const DropPart(ScreenPart.inputGap, ideal: 1),
      DropPart(ScreenPart.input, ideal: height.inputRows),
      if (zone) ...[
        const DropPart(ScreenPart.zoneGap, ideal: 1),
        const DropPart(ScreenPart.zoneHeader, ideal: trayHeaderRows),
        DropPart(ScreenPart.zone, ideal: height.zoneRows),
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
/// both showing, at a one-row status bar.
int chromeRows(HeightClass heightClass) =>
    screenRowsOrder(
          SizeClass(width: WidthClass.s, height: heightClass),
          zone: true,
          queue: true,
          statusBar: true,
        ).parts
        .where((part) => part.key != ScreenPart.timeline)
        .fold(
          0,
          (sum, part) => sum + part.ideal,
        );
