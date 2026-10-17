import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../helpers.dart';
import 'palette_harness.dart';

/// A palette showing [snapshot] alone, opened from the command list.
Future<Palette> showing(PaneSnapshot snapshot) async {
  final palette = Palette(SessionHarness());
  await palette.publish(browsing([simpleCommand('models.installed')]));
  await palette.publish(paneSession([snapshot]));
  return palette;
}

PaneRow row(String id, {List<PaneAction> actions = const []}) =>
    PaneRow(id: id, label: id, actions: actions);

void main() {
  setUpAll(registerPaletteFallbacks);

  group('PaletteLogic panes', () {
    late MockPane pane;
    late List<String> runs;

    setUp(() {
      pane = mockPane();
      runs = [];
    });

    test('a pane shows loading, then its rows, with the keyboard on the '
        'list', () async {
      final palette = await showing(paneSnapshot(id: 1, pane: pane));
      final loading = palette.pane;
      expect(loading, isA<NavigatingPaneState>());
      expect(loading.loading, isTrue);
      expect(loading.paneTrail, ['Local Models', 'Installed']);
      expect(loading.hasPanes, isTrue);
      expect(loading.hasQuery, isTrue);
      expect(loading.visibleRows, isEmpty);
      expect(loading.selectedRow, isNull);
      expect(loading.pane, pane);

      await palette.publish(
        paneSession([
          paneSnapshot(
            id: 1,
            pane: pane,
            content: listing([
              [row('a'), row('b')],
            ]),
            status: const PaneStatus(spans: [PaneSpan('Ready')]),
          ),
        ]),
      );
      final listed = palette.pane;
      expect(listed, isA<NavigatingPaneState>());
      expect(listed.loading, isFalse);
      expect(listed.visibleRows.map((row) => row.id), ['a', 'b']);
      expect(listed.selectedIndex, 0);
      expect(listed.status?.spans.single.text, 'Ready');
      expect(listed.error, isNull);
      expect(listed.pendingAction, isNull);
      expect(palette.updates, 1);
      await palette.dispose();
    });

    test('typing narrows a fuzzy pane itself and hands the keyboard to the '
        'query, telling the session either way', () async {
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [row('alpha'), row('beta')],
            [row('gamma')],
          ]),
        ),
      );
      palette.logic.input(const QueryChanged('gam'));
      final filtering = palette.pane;
      expect(filtering, isA<FilteringPaneState>());
      expect(filtering.query, 'gam');
      expect(filtering.visibleRows.map((row) => row.id), ['gamma']);
      expect(filtering.visibleSections.single.title, 'Section 1');
      expect(filtering.selectedIndex, 0);
      verify(() => palette.commands.searchPane('gam')).called(1);

      palette.logic.input(const QueryChanged('gam'));
      verifyNever(() => palette.commands.searchPane('gam'));

      palette.logic.input(const MoveSelection(0));
      expect(palette.pane, isA<NavigatingPaneState>());
      await palette.dispose();
    });

    test('a search pane lists whatever the session listed', () async {
      pane = mockPane(filter: PaneFilter.search);
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [row('alpha'), row('beta')],
          ]),
        ),
      );
      palette.logic.input(const QueryChanged('zzz'));
      expect(palette.pane.visibleRows, hasLength(2));
      verify(() => palette.commands.searchPane('zzz')).called(1);
      await palette.dispose();
    });

    test('a pane without a query never hands the keyboard to one', () async {
      pane = mockPane(filter: PaneFilter.none);
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [
              row(
                'alpha',
                actions: [demoAction(runs, 'Open', key: const CharKey('o'))],
              ),
            ],
          ]),
        ),
      );
      final state = palette.pane;
      expect(state.hasQuery, isFalse);
      expect(state.offersFilterKey, isFalse);
      expect(state.claimsKey('/'), isFalse);
      expect(state.claimsKey('o'), isTrue);
      palette.logic.input(const PaneKeyPressed('x'));
      expect(palette.pane, isA<NavigatingPaneState>());
      await palette.dispose();
    });

    test('moving clamps to the rows, and new content keeps the selection on '
        'its row', () async {
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [row('a'), row('b'), row('c')],
          ]),
        ),
      );
      palette.logic.input(const MoveSelection(5));
      expect(palette.pane.selectedIndex, 2);
      expect(palette.pane.selectedRow?.id, 'c');
      palette.logic.input(const MoveSelection(-1));
      expect(palette.pane.selectedRow?.id, 'b');
      expect(palette.moves, [2, 1]);

      await palette.publish(
        paneSession([
          paneSnapshot(
            id: 1,
            pane: pane,
            content: listing([
              [row('b'), row('c'), row('a')],
            ]),
          ),
        ]),
      );
      expect(palette.pane.selectedIndex, 0);
      expect(palette.pane.selectedRow?.id, 'b');

      await palette.publish(
        paneSession([
          paneSnapshot(
            id: 1,
            pane: pane,
            content: listing([
              [row('x')],
            ]),
          ),
        ]),
      );
      expect(palette.pane.selectedRow?.id, 'x');
      expect(palette.moves, [2, 1]);
      await palette.dispose();
    });

    test('Enter hands the primary action to the session; keys run row and '
        'band actions while the list has the keyboard', () async {
      final primary = demoAction(runs, 'Open');
      final rowKey = demoAction(runs, 'Delete', key: const CharKey('d'));
      final bandKey = demoAction(runs, 'Refresh', key: const CharKey('r'));
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [
              row('a', actions: [primary, rowKey]),
            ],
          ]),
          status: PaneStatus(spans: const [], actions: [bandKey]),
        ),
      );
      final state = palette.pane;
      expect(state.liveActions, [primary, rowKey]);
      expect(state.bandActions, [bandKey]);
      expect(state.offersFilterKey, isTrue);
      expect(state.claimsKey('d'), isTrue);
      expect(state.claimsKey('r'), isTrue);
      expect(state.claimsKey('/'), isTrue);
      expect(state.claimsKey('q'), isFalse);

      palette.logic
        ..input(const Activate())
        ..input(const PaneKeyPressed('d'))
        ..input(const PaneKeyPressed('r'));
      verifyInOrder([
        () => palette.commands.runPaneAction(primary),
        () => palette.commands.runPaneAction(rowKey),
        () => palette.commands.runPaneAction(bandKey),
      ]);
      expect(palette.pane, isA<NavigatingPaneState>());

      palette.logic.input(const PaneKeyPressed('/'));
      final filtering = palette.pane;
      expect(filtering, isA<FilteringPaneState>());
      expect(filtering.liveActions, [primary]);
      expect(filtering.bandActions, isEmpty);
      expect(filtering.offersFilterKey, isFalse);
      expect(filtering.claimsKey('d'), isFalse);

      palette.logic.input(const PaneKeyPressed('d'));
      verifyNever(() => palette.commands.runPaneAction(rowKey));
      await palette.dispose();
    });

    test('Enter with nothing to run asks nothing of the session', () async {
      final palette = await showing(paneSnapshot(id: 1, pane: pane));
      palette.logic.input(const Activate());
      verifyNever(() => palette.commands.runPaneAction(any()));
      await palette.dispose();
    });

    test('the filter key only offers itself for a secondary action', () async {
      final primary = demoAction(runs, 'Open');
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [
              row('a', actions: [primary]),
            ],
          ]),
        ),
      );
      expect(palette.pane.offersFilterKey, isFalse);
      await palette.dispose();
    });

    test('Esc hands going back to the session', () async {
      final palette = await showing(paneSnapshot(id: 1, pane: pane));
      palette.logic.input(const Back());
      verify(palette.commands.back).called(1);
      await palette.dispose();
    });

    test('a pushed pane gets its own cursor and the keyboard; popping back '
        'finds the selection kept', () async {
      final details = mockPane(title: 'Details', backLabel: 'Back to list');
      final installed = paneSnapshot(
        id: 1,
        pane: pane,
        content: listing([
          [row('a'), row('b')],
        ]),
      );
      final palette = await showing(installed);
      palette.logic
        ..input(const MoveSelection(1))
        ..input(const QueryChanged('b'));
      expect(palette.pane, isA<FilteringPaneState>());
      final first = palette.pane.cursor;

      await palette.publish(
        paneSession([
          installed,
          paneSnapshot(
            id: 2,
            pane: details,
            content: listing([
              [row('q4'), row('q8')],
            ]),
          ),
        ]),
      );
      final pushed = palette.pane;
      expect(pushed, isA<NavigatingPaneState>());
      expect(pushed.paneTrail, ['Local Models', 'Installed', 'Details']);
      expect(pushed.query, '');
      expect(pushed.selectedIndex, 0);
      expect(pushed.visibleRows.map((row) => row.id), ['q4', 'q8']);
      expect(identical(pushed.cursor, first), isFalse);
      expect(palette.moves, [1, 0]);

      palette.logic.input(const MoveSelection(1));
      await palette.publish(paneSession([installed]));
      final popped = palette.pane;
      expect(popped, isA<NavigatingPaneState>());
      expect(identical(popped.cursor, first), isTrue);
      expect(popped.query, 'b');
      expect(popped.visibleRows.map((row) => row.id), ['b']);
      expect(popped.selectedIndex, 0);
      expect(palette.moves, [1, 0, 1, 0]);
      await palette.dispose();
    });

    test('a status tick keeps the keyboard where it was', () async {
      final snapshot = paneSnapshot(
        id: 1,
        pane: pane,
        content: listing([
          [row('a')],
        ]),
      );
      final palette = await showing(snapshot);
      palette.logic.input(const QueryChanged('a'));
      expect(palette.pane, isA<FilteringPaneState>());

      await palette.publish(
        paneSession([
          paneSnapshot(
            id: 1,
            pane: pane,
            content: snapshot.content,
            status: const PaneStatus(spans: [PaneSpan('Busy')]),
            pendingAction: demoAction(runs, 'Open'),
          ),
        ]),
      );
      final state = palette.pane;
      expect(state, isA<FilteringPaneState>());
      expect(state.status?.spans.single.text, 'Busy');
      expect(state.pendingAction, isNotNull);
      expect(state.query, 'a');
      await palette.dispose();
    });

    test('a reopened pane starts over', () async {
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [row('a'), row('b')],
          ]),
        ),
      );
      palette.logic
        ..input(const MoveSelection(1))
        ..input(const QueryChanged('b'));
      await palette.publish(browsing([simpleCommand('models.installed')]));
      expect(palette.logic.value, isA<BrowsingState>());
      expect(palette.logic.value.hasPanes, isFalse);

      await palette.publish(
        paneSession([
          paneSnapshot(
            id: 2,
            pane: pane,
            content: listing([
              [row('a'), row('b')],
            ]),
          ),
        ]),
      );
      final state = palette.pane;
      expect(state, isA<NavigatingPaneState>());
      expect(state.query, '');
      expect(state.selectedIndex, 0);
      expect(palette.moves, [1]);
      await palette.dispose();
    });

    test('a command opened from a pane collects over the trail and comes '
        'back to the pane', () async {
      final snapshot = paneSnapshot(
        id: 1,
        pane: pane,
        content: listing([
          [row('a'), row('b')],
        ]),
      );
      final palette = await showing(snapshot);
      palette.logic.input(const MoveSelection(1));
      final command = simpleCommand('models.download');
      await palette.publish(
        collecting(
          command: command,
          param: const TextParam(key: ParamKey<String>('url'), label: 'URL'),
          trail: const ['Local Models', 'Installed'],
        ),
      );
      final collectingState = palette.logic.value as CollectingState;
      expect(collectingState.hasPanes, isTrue);
      expect(collectingState.paneTrail, ['Local Models', 'Installed']);

      await palette.publish(
        invoking(command, trail: const ['Local Models', 'Installed']),
      );
      expect(palette.logic.value, isA<InvokingState>());

      await palette.publish(
        paneSession([
          paneSnapshot(
            id: 1,
            pane: pane,
            content: snapshot.content,
            error: 'no',
          ),
        ]),
      );
      final back = palette.pane;
      expect(back, isA<NavigatingPaneState>());
      expect(back.selectedIndex, 1);
      expect(back.error, 'no');
      expect(palette.moves, [1]);
      await palette.dispose();
    });

    test('a pane that closes the session asks the host to hide', () async {
      final palette = await showing(paneSnapshot(id: 1, pane: pane));
      await palette.publish(const CommandSessionClosed());
      expect(palette.logic.value, isA<ClosedState>());
      expect(palette.closeRequests, 1);
      await palette.dispose();
    });

    test('the visible rows are worked out once per listing', () async {
      final palette = await showing(
        paneSnapshot(
          id: 1,
          pane: pane,
          content: listing([
            [row('a')],
          ]),
        ),
      );
      final state = palette.pane;
      expect(identical(state.visibleSections, state.visibleSections), isTrue);
      await palette.dispose();
    });
  });

  group('PaneCursor', () {
    test('narrows only a fuzzy pane, and only with a query', () {
      final content = listing([
        [row('alpha'), row('beta')],
      ]);
      final fuzzy = PaneCursor(mockPane())..show(content);
      expect(fuzzy.visibleRows, hasLength(2));
      fuzzy.search('alp');
      expect(fuzzy.visibleRows.map((row) => row.id), ['alpha']);
      expect(fuzzy.content, content);

      final search = PaneCursor(mockPane(filter: PaneFilter.search))
        ..show(content)
        ..search('alp');
      expect(search.visibleRows, hasLength(2));
    });

    test('showing the same listing twice changes nothing', () {
      final content = listing([
        [row('a'), row('b')],
      ]);
      final cursor = PaneCursor(mockPane())
        ..show(content)
        ..select(1);
      final sections = cursor.visibleSections;
      cursor.show(content);
      expect(identical(cursor.visibleSections, sections), isTrue);
      expect(cursor.selectedRowId, 'b');
    });
  });
}
