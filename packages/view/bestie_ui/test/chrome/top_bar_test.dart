import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import 'chrome_harness.dart';

/// The split at M with the chat 65 columns wide, handle included.
const _geometry = TopBarGeometry(
  contentLeft: sidePaddingM,
  contentRight: 65 - handleWidth - sidePaddingM,
  workspaceLeft: 65 + insetPadding,
);

const _tabs = [
  TopBarTab(id: 'properties', label: '{ }'),
  TopBarTab(id: 'details', label: 'Details'),
  TopBarTab(id: 'shell-1', label: 'zsh', closable: true),
];

final class _Calls {
  int toggles = 0;
  int configs = 0;
  int news = 0;
  final selected = <String>[];
  final closed = <String>[];
  final views = <int>[];
  final cycles = <int>[];
}

Component _split(
  _Calls calls, {
  bool collapsed = false,
  List<TopBarTab> tabs = _tabs,
  TopBarGeometry geometry = _geometry,
}) => chromed(
  TopBar(
    onConfig: () => calls.configs++,
    content: SplitContent(
      geometry: geometry,
      collapsed: collapsed,
      onToggle: () => calls.toggles++,
      tabs: tabs,
      activeId: 'details',
      onSelect: calls.selected.add,
      onClose: calls.closed.add,
      onNew: () => calls.news++,
    ),
  ),
);

Component _views(_Calls calls) => chromed(
  TopBar(
    onConfig: () => calls.configs++,
    content: ViewsContent(
      labels: const ['Chat', '{ }', 'Details'],
      activeIndex: 0,
      onSelect: calls.views.add,
      onCycle: calls.cycles.add,
    ),
  ),
);

Component _page(_Calls calls) => chromed(
  TopBar(
    onConfig: () => calls.configs++,
    content: const PageContent('Config'),
  ),
);

Future<void> _golden(String name, Size size, Component bar) =>
    testNocterm(name, size: size, (tester) async {
      await tester.pumpComponent(bar);
      await expectGolden(tester, name);
    });

void main() {
  group('TopBarGeometry', () {
    test('compares by value', () {
      expect(
        _geometry,
        const TopBarGeometry(
          contentLeft: 4,
          contentRight: 60,
          workspaceLeft: 66,
        ),
      );
      expect(
        _geometry.hashCode,
        const TopBarGeometry(
          contentLeft: 4,
          contentRight: 60,
          workspaceLeft: 66,
        ).hashCode,
      );
      expect(
        _geometry,
        isNot(
          const TopBarGeometry(
            contentLeft: 0,
            contentRight: 60,
            workspaceLeft: 66,
          ),
        ),
      );
    });
  });

  group('TopBar at M', () {
    test(
      'lines the brand, toggle and tabs up with the split',
      () => _golden('top_bar_m', referenceM, _split(_Calls())),
    );

    test(
      'keeps only the brand, the toggle and the gear while collapsed',
      () => _golden(
        'top_bar_m_collapsed',
        referenceM,
        _split(_Calls(), collapsed: true),
      ),
    );

    test(
      'drops the Tab hint before the gear gap',
      () => _golden(
        'top_bar_m_crowded',
        referenceM,
        _split(
          _Calls(),
          tabs: [
            ..._tabs,
            for (var index = 2; index < 6; index++)
              TopBarTab(id: 'shell-$index', label: 'zsh', closable: true),
          ],
        ),
      ),
    );

    test('answers clicks on every part', () async {
      await testNocterm('top bar clicks', size: referenceM, (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_split(calls));
        final text = screenText(tester);

        await tester.tap(text.indexOf(TopBar.panesOpen), 0);
        expect(calls.toggles, 1);

        await tester.tap(text.indexOf('{ }'), 0);
        expect(calls.selected, ['properties']);

        await tester.tap(text.indexOf('×'), 0);
        expect(calls.closed, ['shell-1']);

        await tester.tap(text.indexOf('+'), 0);
        expect(calls.news, 1);

        await tester.tap(text.indexOf(TopBar.gear), 0);
        expect(calls.configs, 1);
      });
    });

    test('lifts the toggle out of muted when hovered', () async {
      await testNocterm('toggle hover', size: referenceM, (tester) async {
        await tester.pumpComponent(_split(_Calls()));
        final column = screenText(tester).indexOf(TopBar.panesOpen);

        expect(
          tester.terminalState.getCellAt(column, 0)!.style.color,
          appThemeDefault.textMuted,
        );
        await tester.hover(column, 0);
        expect(
          tester.terminalState.getCellAt(column, 0)!.style.color,
          appThemeDefault.accent.text,
        );
      });
    });
  });

  group('TopBar at S', () {
    test(
      'shows view chips after the brand',
      () => _golden('top_bar_s', referenceS, _views(_Calls())),
    );

    test('selects a view from its chip', () async {
      await testNocterm('view chip click', (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_views(calls));

        await tester.tap(screenText(tester).indexOf('Details'), 0);
        expect(calls.views, [2]);
      });
    });
  });

  group('TopBar at XS', () {
    test(
      'shows the view pill with the Tab hint',
      () => _golden('top_bar_xs', referenceXs, _views(_Calls())),
    );

    test('cycles views from the pill arrows', () async {
      await testNocterm('pill arrows', size: referenceXs, (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_views(calls));
        final text = screenText(tester);

        await tester.tap(text.indexOf('‹'), 0);
        await tester.tap(text.indexOf('›'), 0);
        expect(calls.cycles, [-1, 1]);
      });
    });

    test(
      'drops the Tab hint when the pill leaves no room',
      () => _golden('top_bar_tiny', referenceTiny, _views(_Calls())),
    );
  });

  group('TopBar for a page', () {
    test(
      'names the page in the accent pill',
      () => _golden('top_bar_config', referenceM, _page(_Calls())),
    );

    test('the pill closes the page', () async {
      await testNocterm('config pill click', size: referenceM, (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_page(calls));

        await tester.tap(screenText(tester).indexOf('Config'), 0);
        expect(calls.configs, 1);
      });
    });
  });
}
