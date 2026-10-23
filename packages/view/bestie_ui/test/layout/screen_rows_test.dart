import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart' show Size;
import 'package:test/test.dart';

/// The chat screen's drop order.
void main() {
  final xs = SizeClass.at(referenceXs);
  final s = SizeClass.at(referenceS);
  final m = SizeClass.at(referenceM);
  final tiny = SizeClass.at(referenceTiny);

  DropLayout<ScreenPart> router(SizeClass sizeClass, int rows) =>
      screenRowsOrder(sizeClass, statusBar: true).fit(rows);

  DropLayout<ScreenPart> page(
    SizeClass sizeClass,
    int rows, {
    bool zone = false,
    int queueRows = 0,
  }) => screenRowsOrder(
    sizeClass,
    zoneRows: zone ? zoneRowsRegular : 0,
    queueRows: queueRows,
  ).fit(rows);

  group('the steps', () {
    test('never remove the input', () {
      final removed = screenRowSteps.whereType<RemoveStep<ScreenPart>>().map(
        (step) => step.part,
      );
      expect(removed, isNot(contains(ScreenPart.input)));
    });

    test('shrink the input only to one row', () {
      final shrunk = screenRowSteps.whereType<ShrinkStep<ScreenPart>>().where(
        (step) => step.part == ScreenPart.input,
      );
      expect(shrunk.map((step) => step.to), [1]);
    });

    test('drop the top bar after the blank rows and before the summaries', () {
      final parts = screenRowSteps.map((step) => step.part).toList();
      expect(
        parts.lastIndexOf(ScreenPart.topBar),
        greaterThan(parts.indexOf(ScreenPart.statusGap)),
      );
      expect(
        parts.lastIndexOf(ScreenPart.topBar),
        lessThan(parts.indexOf(ScreenPart.zoneHeader)),
      );
    });

    test('a wrapped top bar gives up its extra rows before the blank rows', () {
      final roomy = screenRowsOrder(m, topBar: 3).fit(40);
      expect(roomy.extentOf(ScreenPart.topBar), 3);
      final short = [
        for (var height = 40; height > 0; height--)
          screenRowsOrder(m, topBar: 3).fit(height),
      ].firstWhere((layout) => layout.extentOf(ScreenPart.topBar) != 3);
      expect(short.extentOf(ScreenPart.topBar), topBarRows);
      expect(short.shows(ScreenPart.topGap), isTrue);
    });
  });

  group('the zone and the queue', () {
    test('are left out at zero rows', () {
      final layout = page(m, 30);
      expect(layout.shows(ScreenPart.queue), isFalse);
      expect(layout.shows(ScreenPart.zone), isFalse);
      expect(layout.shows(ScreenPart.zoneHeader), isFalse);
      expect(layout.shows(ScreenPart.zoneGap), isFalse);
    });

    test('take the rows their content needs', () {
      final layout = screenRowsOrder(m, zoneRows: 2, queueRows: 1).fit(30);
      expect(layout.extentOf(ScreenPart.zone), 2);
      expect(layout.extentOf(ScreenPart.queue), 1);
      expect(layout.extentOf(ScreenPart.zoneHeader), trayHeaderRows);
    });

    test("are capped at the height's zone rows", () {
      final regular = screenRowsOrder(m, zoneRows: 9, queueRows: 9).fit(30);
      expect(regular.extentOf(ScreenPart.zone), zoneRowsRegular);
      expect(regular.extentOf(ScreenPart.queue), zoneRowsRegular);
      final short = screenRowsOrder(s, zoneRows: 9, queueRows: 9).fit(23);
      expect(short.extentOf(ScreenPart.zone), zoneRowsShort);
      expect(short.extentOf(ScreenPart.queue), zoneRowsShort);
    });

    test('shrink to one row, then go, when the screen is short', () {
      const chrome = topBarRows + 1 + timelineMin + 1 + 3 + 1 + 1;
      final shrunk = page(xs, chrome + 2, zone: true, queueRows: 4);
      expect(shrunk.extentOf(ScreenPart.zone), 1);
      expect(shrunk.extentOf(ScreenPart.queue), 1);
      final gone = page(xs, timelineMin + 2, zone: true, queueRows: 4);
      expect(gone.shows(ScreenPart.zone), isFalse);
      expect(gone.shows(ScreenPart.queue), isFalse);
    });
  });

  group('at the reference sizes', () {
    test('120×30 is the first size with everything', () {
      final layout = screenRowsOrder(
        m,
        zoneRows: zoneRowsRegular,
        queueRows: zoneRowsRegular,
        statusBar: true,
      ).fit(referenceM.height.toInt());
      expect(layout.used, 30);
      expect(layout.stepsApplied, 0);
      expect(layout.extentOf(ScreenPart.input), 6);
      expect(layout.extentOf(ScreenPart.zone), 4);
      expect(layout.shows(ScreenPart.statusGap), isTrue);
    });

    test('80×24 keeps the Short ideal with a zone and gives the rest to the '
        'timeline', () {
      final layout = page(s, 23, zone: true);
      expect(layout.stepsApplied, 0);
      expect(layout.extentOf(ScreenPart.input), 3);
      expect(layout.extentOf(ScreenPart.zone), 2);
      expect(layout.shows(ScreenPart.statusGap), isFalse);
      expect(layout.extentOf(ScreenPart.timeline), 13);
    });

    test('48×20 keeps two status rows and shrinks a zone to one row', () {
      expect(router(xs, 20).extentOf(ScreenPart.statusBar), 2);
      final layout = page(xs, 18, zone: true);
      expect(layout.extentOf(ScreenPart.zone), 1);
      expect(layout.extentOf(ScreenPart.timeline), timelineMin);
      expect(layout.extentOf(ScreenPart.input), 3);
    });
  });

  group('below the reference sizes', () {
    test('40×12 with agents: one status row, no top bar or blanks, the zone '
        'down to its header', () {
      final sizeClass = SizeClass.at(const Size(40, 12));
      expect(router(sizeClass, 12).extentOf(ScreenPart.statusBar), 1);
      final layout = page(sizeClass, 11, zone: true);
      expect(layout.shows(ScreenPart.topBar), isFalse);
      expect(layout.shows(ScreenPart.topGap), isFalse);
      expect(layout.shows(ScreenPart.inputGap), isFalse);
      expect(layout.shows(ScreenPart.zoneGap), isFalse);
      expect(layout.extentOf(ScreenPart.input), 1);
      expect(layout.extentOf(ScreenPart.zoneHeader), 1);
      expect(layout.shows(ScreenPart.zone), isFalse);
      expect(layout.extentOf(ScreenPart.timeline), timelineMin);
      expect(layout.used, 11);
    });

    test('40×12 without agents keeps the top bar', () {
      final sizeClass = SizeClass.at(const Size(40, 12));
      final layout = page(sizeClass, 11);
      expect(layout.shows(ScreenPart.topBar), isTrue);
      expect(layout.extentOf(ScreenPart.input), 1);
      expect(layout.extentOf(ScreenPart.timeline), timelineMin);
    });

    test("Terminal.app's floor keeps three timeline rows, the input and the "
        'status bar', () {
      expect(router(tiny, 5).extentOf(ScreenPart.statusBar), 1);
      final layout = page(tiny, 4);
      expect(layout.shows(ScreenPart.topBar), isFalse);
      expect(layout.extentOf(ScreenPart.timeline), 3);
      expect(layout.extentOf(ScreenPart.input), 1);
      expect(layout.used, 4);
    });

    test('20×2 keeps the status bar over the input', () {
      expect(router(tiny, 2).extentOf(ScreenPart.statusBar), 1);
      final layout = page(tiny, 1);
      expect(layout.extentOf(ScreenPart.timeline), 0);
      expect(layout.extentOf(ScreenPart.input), 1);
    });

    test('20×1 is the input alone', () {
      expect(router(tiny, 1).shows(ScreenPart.statusBar), isFalse);
      final layout = page(tiny, 1);
      expect(layout.extentOf(ScreenPart.input), 1);
      expect(layout.used, 1);
    });

    test('the second status row goes once the input has shrunk', () {
      const fullChrome = topBarRows + 1 + timelineMin + 1 + 3 + statusBarRowsXs;
      expect(router(xs, fullChrome).extentOf(ScreenPart.statusBar), 2);
      expect(router(xs, fullChrome - 2).extentOf(ScreenPart.statusBar), 2);
      expect(router(xs, fullChrome - 3).extentOf(ScreenPart.statusBar), 1);
    });

    test('S never has a second status row', () {
      expect(router(s, 100).extentOf(ScreenPart.statusBar), 1);
    });
  });
}
