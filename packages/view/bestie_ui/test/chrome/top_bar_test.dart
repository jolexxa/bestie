import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

import 'chrome_harness.dart';

/// The split at M with the chat 65 columns wide, handle included.
const _geometry = TopBarGeometry(
  contentLeft: sidePaddingM,
  contentRight: 65 - handleWidth - sidePaddingM,
  workspaceLeft: 65 + insetPadding,
);

const _inspectorTabs = [
  TopBarTab(id: 'details', label: 'Details'),
  TopBarTab(id: 'properties', label: '{ }'),
];

const _shellTabs = [TopBarTab(id: 'shell-1', label: 'zsh', closable: true)];

const _views = [
  TopBarTab(id: 'chat', label: 'Chat'),
  TopBarTab(id: 'details', label: 'Details'),
  TopBarTab(id: 'properties', label: '{ }'),
];

/// The inspector's tabs with `{ }` keeping its slot but not on offer.
const _spaced = [
  TopBarTab(id: 'details', label: 'Details'),
  TopBarTab(id: 'properties', label: '{ }', placeholder: true),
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
  List<TopBarTab> inspectorTabs = _inspectorTabs,
  List<TopBarTab> shellTabs = _shellTabs,
  TopBarGeometry geometry = _geometry,
  String activeId = 'details',
  int rows = topBarRows,
}) => chromed(
  TopBar(
    onConfig: () => calls.configs++,
    rows: rows,
    content: _splitContent(
      calls,
      collapsed: collapsed,
      inspectorTabs: inspectorTabs,
      shellTabs: shellTabs,
      geometry: geometry,
      activeId: activeId,
    ),
  ),
);

SplitContent _splitContent(
  _Calls calls, {
  bool collapsed = false,
  List<TopBarTab> inspectorTabs = _inspectorTabs,
  List<TopBarTab> shellTabs = _shellTabs,
  TopBarGeometry geometry = _geometry,
  String activeId = 'details',
}) => SplitContent(
  geometry: geometry,
  collapsed: collapsed,
  onToggle: () => calls.toggles++,
  inspectorTabs: inspectorTabs,
  shellTabs: shellTabs,
  activeId: activeId,
  onSelect: calls.selected.add,
  onClose: calls.closed.add,
  onNew: () => calls.news++,
);

List<TopBarTab> _shells(int count) => [
  for (var index = 1; index <= count; index++)
    TopBarTab(id: 'shell-$index', label: 'zsh', closable: true),
];

Component _viewsBar(_Calls calls, {List<TopBarTab> views = _views}) => chromed(
  TopBar(
    onConfig: () => calls.configs++,
    content: ViewsContent(
      views: views,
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
      'wraps the shell tabs onto rows from the workspace edge',
      () => _golden(
        'top_bar_m_crowded',
        const Size(120, 4),
        _split(_Calls(), shellTabs: _shells(6), rows: 3),
      ),
    );

    test('leaves rows past the ones it was given off', () async {
      await testNocterm('one row', size: const Size(120, 4), (tester) async {
        await tester.pumpComponent(_split(_Calls(), shellTabs: _shells(6)));
        expect(screenText(tester).split('\n')[1], isEmpty);
      });
    });

    test(
      'keeps the shell tabs put while { } is not on offer',
      () => _golden(
        'top_bar_m_spacer',
        referenceM,
        _split(_Calls(), inspectorTabs: _spaced),
      ),
    );

    test('a placeholder tab answers no click', () async {
      await testNocterm('spacer click', size: referenceM, (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_split(calls, inspectorTabs: _spaced));
        final text = screenText(tester);
        expect(text, isNot(contains('{ }')));

        final spacer =
            text.indexOf('Details') +
            'Details'.length +
            pillPadding +
            chipGap +
            1;
        await tester.tap(spacer, 0);
        expect(calls.selected, isEmpty);
      });
    });

    test('leads the tabs with the Ctrl+T hint over the workspace', () async {
      await testNocterm('hint leads', size: referenceM, (tester) async {
        await tester.pumpComponent(_split(_Calls(), shellTabs: const []));
        final text = screenText(tester);
        expect(text.indexOf(TopBar.nextTabKey), _geometry.workspaceLeft);
        expect(
          text.indexOf('Details'),
          _geometry.workspaceLeft +
              TopBar.nextTabHintWidth +
              hintGap +
              pillPadding,
        );
        final key = tester.terminalState
            .getCellAt(_geometry.workspaceLeft, 0)!
            .style;
        expect(key.color, appThemeDefault.textFaint);
      });
    });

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

        await tester.tap(text.indexOf('+', text.indexOf('×')), 0);
        expect(calls.news, 1);

        await tester.tap(text.indexOf(TopBar.gear), 0);
        expect(calls.configs, 1);
      });
    });

    test('names Ctrl+N on the + and Ctrl+W on the shown shell only while '
        'hovered', () async {
      await testNocterm('shell keys', size: referenceM, (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_split(calls, activeId: 'shell-1'));
        var text = screenText(tester);
        expect(text, isNot(contains(TopBar.newShellHint.key)));
        expect(text, isNot(contains(TopBar.closeShellKey)));

        final plus = text.indexOf('+', text.indexOf('×'));
        await tester.hover(plus, 0);
        text = screenText(tester);
        expect(text, contains(' ${TopBar.newShellHint.key} + '));
        expect(
          tester.terminalState
              .getCellAt(text.indexOf(TopBar.newShellHint.key), 0)!
              .style
              .backgroundColor,
          appThemeDefault.surfaceChipHover,
        );
        await tester.tap(text.indexOf(TopBar.newShellHint.key), 0);
        expect(calls.news, 1);

        await tester.hover(screenText(tester).indexOf('×'), 0);
        text = screenText(tester);
        expect(text, contains(' zsh ${TopBar.closeShellKey} × '));
        expect(text, isNot(contains(TopBar.newShellHint.key)));
        await tester.tap(text.indexOf(TopBar.closeShellKey), 0);
        expect(calls.closed, ['shell-1']);
      });
    });

    test('a shell in the background names no key on its ×', () async {
      await testNocterm('background shell', size: referenceM, (tester) async {
        await tester.pumpComponent(_split(_Calls()));
        await tester.hover(screenText(tester).indexOf('×'), 0);
        expect(screenText(tester), isNot(contains(TopBar.closeShellKey)));
      });
    });

    test('keeps a blank gap before the + without shells', () async {
      await testNocterm('no shells', size: referenceM, (tester) async {
        await tester.pumpComponent(_split(_Calls(), shellTabs: const []));
        expect(
          screenText(tester),
          contains('{ }${' ' * (2 * pillPadding + tabGroupGap)}+'),
        );
      });
    });

    test(
      'leads the toggle with its key, and the gear only while hovered',
      () async {
        await testNocterm('top bar keys', size: referenceM, (tester) async {
          final calls = _Calls();
          await tester.pumpComponent(_split(calls, shellTabs: const []));
          var text = screenText(tester);
          expect(text, contains('${TopBar.toggleKey} ${TopBar.panesOpen}'));
          expect(text, isNot(contains(TopBar.configHint.key)));
          expect(
            tester.terminalState
                .getCellAt(text.indexOf(TopBar.gear), 0)!
                .style
                .backgroundColor,
            appThemeDefault.surfaceChip,
          );

          await tester.hover(text.indexOf(TopBar.gear), 0);
          text = screenText(tester);
          expect(text, contains('${TopBar.configHint.key} ${TopBar.gear}'));
          final configKey = text.indexOf(TopBar.configHint.key);
          final key = tester.terminalState.getCellAt(configKey, 0)!.style;
          expect(key.color, appThemeDefault.textFaint);
          expect(key.fontWeight, isNot(FontWeight.bold));
          expect(key.backgroundColor, appThemeDefault.surfaceChipHover);

          await tester.tap(configKey, 0);
          expect(calls.configs, 1);
          await tester.tap(text.indexOf(TopBar.toggleKey), 0);
          expect(calls.toggles, 1);
        });
      },
    );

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

  group('TopBarRows', () {
    TopBarContent content({int shells = 1, bool collapsed = false}) =>
        _splitContent(
          _Calls(),
          shellTabs: _shells(shells),
          collapsed: collapsed,
          activeId: 'shell-1',
        );

    int rowsAt(int width, {int shells = 1, bool collapsed = false}) =>
        content(shells: shells, collapsed: collapsed).rowsAt(width);

    int narrowestOneRow({int shells = 1}) => [
      for (var width = 60; width < 200; width++)
        if (rowsAt(width, shells: shells) == 1) width,
    ].first;

    test('wants one row while every tab fits', () {
      expect(rowsAt(120), 1);
    });

    test('wraps the shells that run out of room', () {
      expect(rowsAt(120, shells: 6), 2);
      expect(rowsAt(120, shells: 12), 3);
    });

    test('wants one row collapsed, for views and for a page', () {
      expect(rowsAt(120, shells: 20, collapsed: true), 1);
      expect(
        ViewsContent(
          views: _views,
          activeIndex: 0,
          onSelect: (_) {},
          onCycle: (_) {},
        ).rowsAt(40),
        1,
      );
      expect(const PageContent('Config').rowsAt(40), 1);
    });

    test('keeps the + on the first row while it fits at rest, naming its key '
        'in the room kept for the gear', () async {
      final fits = narrowestOneRow();
      expect(rowsAt(fits - 1), 2);
      await testNocterm(
        'hover at the edge',
        size: Size(fits.toDouble(), 1),
        (tester) async {
          await tester.pumpComponent(_split(_Calls(), activeId: 'shell-1'));
          final text = screenText(tester);
          await tester.hover(text.indexOf('+', text.indexOf('×')), 0);
          expect(
            screenText(tester),
            contains(' ${TopBar.newShellHint.key} + '),
          );
          await tester.hover(text.indexOf(TopBar.gear), 0);
          expect(
            screenText(tester),
            contains(' ${TopBar.configHint.key} ${TopBar.gear}'),
          );
        },
      );
    });

    test('a hovered × clips what follows it rather than rewrap', () async {
      final fits = narrowestOneRow();
      await testNocterm(
        'clip at the edge',
        size: Size(fits.toDouble(), 2),
        (tester) async {
          await tester.pumpComponent(
            _split(_Calls(), activeId: 'shell-1', rows: 2),
          );
          await tester.hover(screenText(tester).indexOf('×'), 0);
          final lines = screenText(tester).split('\n');
          expect(lines[0], contains(' zsh ${TopBar.closeShellKey} × '));
          expect(lines[1].trim(), isEmpty);
        },
      );
    });

    test('starts the rows after the first at the workspace edge', () async {
      await testNocterm('wrapped row', size: const Size(120, 2), (
        tester,
      ) async {
        await tester.pumpComponent(
          _split(_Calls(), shellTabs: _shells(6), rows: 2),
        );
        final lines = screenText(tester).split('\n');
        expect(
          lines[1].length - lines[1].trimLeft().length,
          lines[0].indexOf(TopBar.nextTabKey) + pillPadding,
        );
      });
    });
  });

  group('TopBar at S', () {
    test(
      'shows view chips after the brand',
      () => _golden('top_bar_s', referenceS, _viewsBar(_Calls())),
    );

    test('selects a view from its chip', () async {
      await testNocterm('view chip click', (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_viewsBar(calls));

        await tester.tap(screenText(tester).indexOf('{ }'), 0);
        expect(calls.views, [2]);
      });
    });

    test('a placeholder view keeps its cells and answers no click', () async {
      await testNocterm('view spacer', (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(
          _viewsBar(
            calls,
            views: const [
              TopBarTab(id: 'chat', label: 'Chat'),
              TopBarTab(id: 'details', label: 'Details', placeholder: true),
              TopBarTab(id: 'properties', label: '{ }'),
            ],
          ),
        );
        final text = screenText(tester);
        expect(text, isNot(contains('Details')));
        expect(
          text.indexOf('{ }') - text.indexOf('Chat'),
          Chip.widthOf('Chat', closable: false) +
              chipGap +
              Chip.widthOf('Details', closable: false) +
              chipGap,
        );

        await tester.tap(text.indexOf('Chat') + 8, 0);
        expect(calls.views, isEmpty);
      });
    });
  });

  group('TopBar at XS', () {
    test(
      'shows the view pill with the Ctrl+T hint',
      () => _golden('top_bar_xs', referenceXs, _viewsBar(_Calls())),
    );

    test('cycles views from the pill arrows', () async {
      await testNocterm('pill arrows', size: referenceXs, (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_viewsBar(calls));
        final text = screenText(tester);

        await tester.tap(text.indexOf('‹'), 0);
        await tester.tap(text.indexOf('›'), 0);
        expect(calls.cycles, [-1, 1]);
      });
    });

    test(
      'drops the Ctrl+T hint when the pill leaves no room',
      () => _golden('top_bar_tiny', referenceTiny, _viewsBar(_Calls())),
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
