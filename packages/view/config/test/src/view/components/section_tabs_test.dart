import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import '../view_harness.dart';

const _pages = [
  ConfigDocumentPage(id: 'app', label: 'App'),
  ConfigDocumentPage(id: 'credits', label: 'Credits'),
];

void main() {
  test('marks the selected page and mutes the rest', () async {
    await testNocterm('section tabs', size: const Size(12, 4), (tester) async {
      await tester.pumpComponent(
        themed(const SectionTabs(pages: _pages, selectedPageId: 'credits')),
      );
      await expectGolden(tester, 'section_tabs');
      final selected = tester.terminalState.getCellAt(3, 2)!.style;
      expect(selected.color, appThemeDefault.accent.text);
      expect(selected.fontWeight, FontWeight.bold);
      expect(
        tester.terminalState.getCellAt(3, 1)!.style.color,
        appThemeDefault.textMuted,
      );
    });
  });

  test('lifts a page under the mouse and selects it on a click', () async {
    await testNocterm('section tab click', size: const Size(12, 4), (
      tester,
    ) async {
      final selected = <int>[];
      await tester.pumpComponent(
        themed(
          SectionTabs(
            pages: _pages,
            selectedPageId: 'app',
            onSelectPage: selected.add,
          ),
        ),
      );

      await tester.hover(3, 2);
      expect(
        tester.terminalState.getCellAt(3, 2)!.style.backgroundColor,
        appThemeDefault.surfaceHover,
      );
      await tester.tap(3, 2);
      expect(selected, [1]);
    });
  });
}
