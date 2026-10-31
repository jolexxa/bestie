import 'package:bestie_chat_view/src/view/components/agents_zone/zone_fit.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

ZoneFit _fit({
  required int measure,
  int contentLeft = 40,
  int paneWidth = 300,
  int sidePadding = 2,
}) => ZoneFit.of(
  column: ChatColumn(
    contentLeft: contentLeft,
    measure: measure,
    hanging: true,
  ),
  paneWidth: paneWidth,
  sidePadding: sidePadding,
);

void main() {
  group('ZoneFit', () {
    test('overhangs the content column, split evenly', () {
      final fit = _fit(contentLeft: 60, measure: 50);

      expect(fit.width, 50 + zoneOverhang);
      expect(fit.left, 60 - zoneOverhang ~/ 2);
    });

    test('stands the trays side by side from twoTraysMin', () {
      final fit = _fit(measure: twoTraysMin - zoneOverhang);

      expect(fit.width, twoTraysMin);
      expect(
        fit,
        isA<TwoTrays>()
            .having((trays) => trays.agentsWidth, 'agentsWidth', 40)
            .having((trays) => trays.jobsLeft, 'jobsLeft', 40 + labelGap)
            .having((trays) => trays.jobsWidth, 'jobsWidth', 34),
      );
    });

    test('drills into one tray a cell narrower', () {
      final fit = _fit(measure: twoTraysMin - zoneOverhang - 1);

      expect(fit.width, twoTraysMin - 1);
      expect(fit, isA<OneTray>());
    });

    test('caps at zoneMax', () {
      expect(_fit(measure: 100).width, zoneMax);
    });

    test('keeps clear of the side padding in a narrow pane', () {
      final fit = _fit(contentLeft: 4, measure: 52, paneWidth: 60);

      expect(fit.width, 56);
      expect(fit.left, 2);
    });

    test('slides in from an edge rather than spill past it', () {
      final fit = _fit(contentLeft: 4, measure: 40, paneWidth: 100);

      expect(fit.width, 80);
      expect(fit.left, 2);
    });

    test('takes no width when the pane has no room', () {
      expect(_fit(measure: 0, paneWidth: 3).width, 0);
    });
  });
}
