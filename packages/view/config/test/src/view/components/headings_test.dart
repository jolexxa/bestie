import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import '../view_harness.dart';

void main() {
  test('a page header titles the page over a divider', () async {
    await testNocterm('page header', size: const Size(30, 5), (tester) async {
      await tester.pumpComponent(themed(const PageHeader(title: 'Model')));
      await expectGolden(tester, 'page_header');
      final title = tester.terminalState.getCellAt(2, 1)!.style;
      expect(title.color, appThemeDefault.primary);
      expect(title.fontWeight, FontWeight.bold);
    });
  });

  test('a section heading shouts its label between spacers', () async {
    await testNocterm('section heading', size: const Size(30, 5), (
      tester,
    ) async {
      await tester.pumpComponent(
        themed(const SectionHeading(label: 'Sampling')),
      );
      await expectGolden(tester, 'section_heading');
    });
  });

  test('a section heading under a page header drops its top spacer', () async {
    await testNocterm('section heading flush', size: const Size(30, 5), (
      tester,
    ) async {
      await tester.pumpComponent(
        themed(
          const SectionHeading(label: 'Sampling', suppressTopSpacer: true),
        ),
      );
      expect(screenText(tester).split('\n').first, '  SAMPLING');
    });
  });
}
