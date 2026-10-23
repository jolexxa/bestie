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
}) => chromed(
  TopBar(
    onConfig: () => calls.configs++,
    content: SplitContent(
      geometry: geometry,
      collapsed: collapsed,
      onToggle: () => calls.toggles++,
      inspectorTabs: inspectorTabs,
      shellTabs: shellTabs,
      activeId: activeId,
      onSelect: calls.selected.add,
      onClose: calls.closed.add,
      onNew: () => calls.news++,
    ),
  ),
);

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
      'clips the shell tabs before the gear gap',
      () => _golden(
        'top_bar_m_crowded',
        referenceM,
        _split(
          _Calls(),
          shellTabs: [
            ..._shellTabs,
            for (var index = 2; index < 7; index++)
              TopBarTab(id: 'shell-$index', label: 'zsh', closable: true),
          ],
        ),
      ),
    );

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

    test('leads the tabs with the Tab hint over the workspace', () async {
      await testNocterm('hint leads', size: referenceM, (tester) async {
        await tester.pumpComponent(_split(_Calls()));
        final text = screenText(tester);
        expect(
          text.indexOf(TopBar.tabKey),
          _geometry.workspaceLeft,
        );
        expect(
          text.indexOf('Details'),
          _geometry.workspaceLeft + TopBar.tabHintWidth + hintGap + pillPadding,
        );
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

    test('names the shell keys: Ctrl+T before the shells, Ctrl+N on the '
        '+, Ctrl+W on the shown shell', () async {
      await testNocterm('shell keys', size: const Size(140, 1), (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_split(calls, activeId: 'shell-1'));
        final text = screenText(tester);

        expect(
          text,
          contains(
            '{ }${' ' * (pillPadding + hintGap)}${TopBar.nextTabKey}'
            '${' ' * hintGap} zsh ${TopBar.closeShellKey} × ',
          ),
        );
        expect(text, contains('${TopBar.newShellHint.key}  +'));
        final key = tester.terminalState
            .getCellAt(
              text.indexOf(TopBar.nextTabKey),
              0,
            )!
            .style;
        expect(key.color, appThemeDefault.textFaint);

        await tester.tap(text.indexOf(TopBar.newShellHint.key), 0);
        expect(calls.news, 1);
        await tester.tap(text.indexOf(TopBar.closeShellKey), 0);
        expect(calls.closed, ['shell-1']);
      });
    });

    test(
      'gives up Ctrl+W, then Ctrl+N, then Ctrl+T as room runs out',
      () async {
        final namedAt = {
          127: [
            TopBar.nextTabKey,
            TopBar.newShellHint.key,
            TopBar.closeShellKey,
          ],
          120: [TopBar.nextTabKey, TopBar.newShellHint.key],
          113: [TopBar.nextTabKey],
          106: <String>[],
        };
        for (final MapEntry(key: width, value: named) in namedAt.entries) {
          await testNocterm(
            'shell keys at $width',
            size: Size(width.toDouble(), 1),
            (
              tester,
            ) async {
              await tester.pumpComponent(_split(_Calls(), activeId: 'shell-1'));
              final text = screenText(tester);
              for (final key in [
                TopBar.nextTabKey,
                TopBar.newShellHint.key,
                TopBar.closeShellKey,
              ]) {
                expect(
                  text.contains(key),
                  named.contains(key),
                  reason: '$key at $width',
                );
              }
            },
          );
        }
      },
    );

    test('keeps a blank gap and no close key without a shown shell', () async {
      await testNocterm('no shells', size: referenceM, (tester) async {
        await tester.pumpComponent(_split(_Calls(), shellTabs: const []));
        final text = screenText(tester);

        expect(text, isNot(contains(TopBar.nextTabKey)));
        expect(
          text,
          contains(
            '{ }${' ' * (pillPadding + tabGroupGap)}'
            '${TopBar.newShellHint.key}',
          ),
        );
      });
      await testNocterm('background shell', size: referenceM, (tester) async {
        await tester.pumpComponent(_split(_Calls()));
        expect(screenText(tester), isNot(contains(TopBar.closeShellKey)));
      });
    });

    test('leads the gear and the toggle with their keys', () async {
      await testNocterm('top bar keys', size: referenceM, (tester) async {
        final calls = _Calls();
        await tester.pumpComponent(_split(calls, shellTabs: const []));
        final text = screenText(tester);
        final configKey = text.indexOf(TopBar.configHint.key);
        final toggleKey = text.indexOf(TopBar.toggleKey);

        expect(text, contains('${TopBar.configHint.key} ${TopBar.gear}'));
        expect(text, contains('${TopBar.toggleKey} ${TopBar.panesOpen}'));
        final key = tester.terminalState.getCellAt(configKey, 0)!.style;
        expect(key.color, appThemeDefault.textFaint);
        expect(key.fontWeight, isNot(FontWeight.bold));

        await tester.tap(configKey, 0);
        expect(calls.configs, 1);
        await tester.tap(toggleKey, 0);
        expect(calls.toggles, 1);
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
      'shows the view pill with the Tab hint',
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
      'drops the Tab hint when the pill leaves no room',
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
