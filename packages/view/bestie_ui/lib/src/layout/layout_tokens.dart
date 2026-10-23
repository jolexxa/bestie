import 'dart:math' as math;

import 'package:bestie_ui/src/layout/breakpoints.dart';

// Base tokens are design decisions; derived values below them are formulas
// over the base tokens. Everything is in cells (columns) and rows.

/// Narrowest workspace pane: the inspector's XS reference width.
const int workspaceMin = 48;

/// Timeline rows a height class must leave.
const int timelineMin = 9;

/// Narrowest reading measure (chat, config); below it labels go run-in.
const int measureMin = 56;

/// Widest reading measure.
const int measureMax = 100;

/// Chat text, user shells, config and the status bar's edges, at XS.
const int sidePaddingXs = 2;

/// Side padding at S.
const int sidePaddingS = 3;

/// Side padding at M.
const int sidePaddingM = 4;

/// The inspector's side padding at every size.
const int insetPadding = 1;

/// Rows inside a card or well; one-row cards have none.
const int cardPaddingRows = 1;

/// Columns inside a card or well at XS and S.
const int cardPaddingColumnsNarrow = 1;

/// Columns inside a card or well at M.
const int cardPaddingColumnsM = 2;

/// Inside a pill or chip.
const int pillPadding = 1;

/// Between chips.
const int chipGap = 1;

/// A hanging label to its content.
const int labelGap = 2;

/// The spinner glyph and the space after it.
const int spinnerSlot = 2;

/// The selection bar and the cell between it and the content.
const int barInset = 2;

/// A thread card from the left edge of the inspector's well.
const int threadCardInset = 2;

/// A hanging speaker label to its content.
const int speakerGap = 4;

/// Before a key hint that follows other content.
const int hintGap = 2;

/// Between the status bar's readings when there is room.
const int readingGap = 3;

/// The split's drag handle.
const int handleWidth = 1;

const int scrollbarWidth = 1;

/// Config's control column, beside the label.
const int controlWidth = 34;

/// Shortest slider track: one cell per tenth of the range.
const int trackMin = 10;

/// Config's outline.
const int outlineWidth = 20;

/// The palette's list column, narrowest and widest.
const int paletteListMin = 40;
const int paletteListMax = 48;

/// The palette's pane column, narrowest and widest.
const int palettePaneMin = 56;
const int palettePaneMax = 72;

/// Palette card height cap.
const int paletteMaxRows = 40;

/// Rows the palette keeps clear of the top and status bars.
const int paletteInset = 3;

/// The agents & jobs zone overhangs the content column by this, split evenly.
const int zoneOverhang = 40;

/// Widest the zone gets.
const int zoneMax = 120;

/// Narrowest zone that holds the Agents and Jobs trays side by side.
const int twoTraysMin = 76;

/// The Agents tray's share of a two-tray zone.
const double agentsShare = 0.55;

/// Least gap before the top bar's `⚙`.
const int gearGap = 3;

/// Least gap between the collapse toggle and the workspace tabs.
const int toggleGap = 6;

/// Between the inspector's tabs and the shell tabs.
const int tabGroupGap = 3;

/// Property rows a thread card shows before the first content section.
const int previewRows = 3;

/// Rows of a thread card's body: the last of its output or prose, the first
/// of a diff.
const int threadWindowRows = 8;

/// Rows an agent's shell keeps, whatever the pane that views it.
const int agentShellRows = 24;

// Rows the chrome takes, by height class.

const int topBarRows = 1;
const int statusBarRows = 1;

/// XS keeps a second status row while the screen has room for it.
const int statusBarRowsXs = 2;

/// A tray's minor-tier header.
const int trayHeaderRows = 1;

const int inputRowsShort = 3;
const int inputRowsRegular = 6;

/// The narrowest the input's text field gets before the mascot beside it
/// gives way.
const int inputFieldMin = 20;

/// The input's text field to the mascot beside it.
const int mascotGap = 2;

/// Rows the agents & jobs zone and the message queue each show before they
/// scroll.
const int zoneRowsShort = 2;
const int zoneRowsRegular = 4;

extension WidthClassTokens on WidthClass {
  int get sidePadding => switch (this) {
    WidthClass.xs => sidePaddingXs,
    WidthClass.s => sidePaddingS,
    WidthClass.m => sidePaddingM,
  };

  int get cardPaddingColumns => switch (this) {
    WidthClass.xs || WidthClass.s => cardPaddingColumnsNarrow,
    WidthClass.m => cardPaddingColumnsM,
  };
}

extension HeightClassTokens on HeightClass {
  int get inputRows => switch (this) {
    HeightClass.short => inputRowsShort,
    HeightClass.regular => inputRowsRegular,
  };

  /// Rows the zone shows; the queue shows the same.
  int get zoneRows => switch (this) {
    HeightClass.short => zoneRowsShort,
    HeightClass.regular => zoneRowsRegular,
  };
}

/// Narrowest chat pane: the measure with M's padding either side.
const int chatMin = measureMin + 2 * sidePaddingM;

/// The workspace a user shell wants: a classic 80-column terminal plus M's
/// padding and a scrollbar.
final int workspaceIdeal =
    WidthClass.s.minColumns + 2 * sidePaddingM + scrollbarWidth;

/// The workspace's default width in a terminal [columns].
int workspaceWidth(int columns) => math.min(
  workspaceIdeal,
  math.min(
    (columns - handleWidth) ~/ 2 - 1,
    columns - handleWidth - chatMin,
  ),
);
