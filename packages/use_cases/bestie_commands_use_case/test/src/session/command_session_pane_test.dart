import 'dart:async';

import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:command_protocol/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../helpers.dart';

/// A session opened on [pane]'s command, with [also] listed beside it.
CommandsUseCase openOn(Pane pane, {List<Command> also = const []}) {
  final installed = simpleCommand(
    'models.installed',
    group: 'Local Models',
    pane: pane,
  );
  return sessionOf([installed, ...also])..activate(installed);
}

PaneAction primaryOf(CommandsUseCase useCase, String rowId) => paneOf(useCase)
    .visible
    .content!
    .rows
    .singleWhere((row) => row.id == rowId)
    .actionFor(const PrimaryKey())!;

void main() {
  group('CommandsUseCase panes', () {
    late PaneHarness pane;

    setUp(() {
      pane = PaneHarness(title: 'Installed');
      addTearDown(pane.close);
    });

    test('a pane command opens its pane and follows its streams', () async {
      final useCase = openOn(pane.pane);
      var snapshot = paneOf(useCase);
      expect(snapshot.trail, ['Local Models', 'Installed']);
      expect(snapshot.visible.pane, same(pane.pane));
      expect(snapshot.visible.loading, isTrue);
      expect(snapshot.visible.status, isNull);
      expect(snapshot.visible.listedQuery, '');
      expect(pane.queries, ['']);
      expect(pane.watched, isTrue);
      expect(pane.statusWatched, isTrue);

      pane.content.add(
        listing([
          [const PaneRow(id: 'a', label: 'Alpha')],
          [const PaneRow(id: 'b', label: 'Beta')],
        ]),
      );
      pane.status.add(const PaneStatus(spans: [PaneSpan('ready')]));
      await settle();
      snapshot = paneOf(useCase);
      expect(snapshot.visible.loading, isFalse);
      expect(snapshot.visible.content!.rows.map((row) => row.id), ['a', 'b']);
      expect(snapshot.visible.status?.spans.single.text, 'ready');

      pane.status.add(null);
      await settle();
      expect(paneOf(useCase).visible.status, isNull);

      await useCase.dispose();
    });

    test('a fuzzy pane keeps its listing on a query and clears its '
        'error', () async {
      final useCase = openOn(pane.pane);
      pane.content.addError(StateError('catalog unreachable'));
      await settle();
      expect(paneOf(useCase).visible.error, contains('catalog unreachable'));

      useCase.searchPane('google');
      final snapshot = paneOf(useCase);
      expect(snapshot.visible.error, isNull);
      expect(snapshot.visible.listedQuery, 'google');
      expect(pane.queries, [''], reason: 'the front end filters by itself');

      await useCase.dispose();
    });

    test('a searching pane re-lists per query and drops stale '
        'answers', () async {
      final searching = MockPane();
      final answers = <String, StreamController<PaneContent>>{};
      when(() => searching.title).thenReturn('Download');
      when(() => searching.filter).thenReturn(PaneFilter.search);
      when(() => searching.status).thenAnswer((_) => const Stream.empty());
      when(() => searching.content(any())).thenAnswer((invocation) {
        final controller = StreamController<PaneContent>();
        addTearDown(controller.close);
        answers[invocation.positionalArguments.single as String] = controller;
        return controller.stream;
      });

      final useCase = openOn(searching)..searchPane('gemma');
      verifyInOrder([
        () => searching.content(''),
        () => searching.content('gemma'),
      ]);

      answers['']!.add(
        listing([
          [const PaneRow(id: 'stale', label: 'Stale')],
        ]),
      );
      answers['gemma']!.add(
        listing([
          [const PaneRow(id: 'g', label: 'unrelated words')],
        ]),
      );
      await settle();
      expect(paneOf(useCase).visible.content!.rows.single.id, 'g');

      await useCase.dispose();
    });

    test('an action runs, and its rejection shows until the next action or '
        'query', () async {
      final runs = <String>[];
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction(runs, 'Use', result: const PaneRejected('busy')),
              ],
            ),
            PaneRow(
              id: 'b',
              label: 'Beta',
              actions: [demoAction(runs, 'Stay')],
            ),
            PaneRow(
              id: 'c',
              label: 'Gamma',
              actions: [
                PaneAction.primary(
                  label: 'Break',
                  invoke: () async => throw StateError('disk gone'),
                ),
              ],
            ),
          ],
        ]),
      );
      await settle();

      useCase.runPaneAction(primaryOf(useCase, 'a'));
      expect(paneOf(useCase).visible.pendingAction?.label, 'Use');
      await settle();
      expect(runs, ['Use']);
      expect(paneOf(useCase).visible.error, 'busy');
      expect(paneOf(useCase).visible.pendingAction, isNull);

      useCase.searchPane('x');
      expect(paneOf(useCase).visible.error, isNull);
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      expect(paneOf(useCase).visible.error, 'busy');

      useCase.runPaneAction(primaryOf(useCase, 'b'));
      expect(paneOf(useCase).visible.error, isNull);
      await settle();
      expect(runs, ['Use', 'Use', 'Stay']);

      useCase.runPaneAction(primaryOf(useCase, 'c'));
      await settle();
      expect(paneOf(useCase).visible.error, contains('disk gone'));

      await useCase.dispose();
    });

    test('a pushed pane nests under the breadcrumb and back returns to the '
        'pane underneath, then to the commands', () async {
      final inner = PaneHarness(title: 'gemma-4', filter: PaneFilter.none);
      addTearDown(inner.close);
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'b',
              label: 'Beta',
              actions: [
                demoAction([], 'Open', result: PanePush(inner.pane)),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase
        ..searchPane('Beta')
        ..runPaneAction(primaryOf(useCase, 'b'));
      await settle();

      var snapshot = paneOf(useCase);
      expect(snapshot.panes, hasLength(2));
      expect(snapshot.visible.pane, same(inner.pane));
      expect(snapshot.trail, ['Local Models', 'Installed', 'gemma-4']);
      expect(snapshot.visible.loading, isTrue);
      expect(snapshot.panes.first.id, isNot(snapshot.visible.id));
      expect(inner.watched, isTrue);
      expect(pane.watched, isFalse);

      useCase.back();
      snapshot = paneOf(useCase);
      expect(snapshot.visible.pane, same(pane.pane));
      expect(snapshot.visible.listedQuery, 'Beta');
      expect(snapshot.visible.loading, isFalse, reason: 'the listing stays');
      expect(inner.watched, isFalse);
      expect(pane.watched, isTrue);
      expect(pane.queries, ['', ''], reason: 'listened to again');

      useCase.back();
      expect(useCase.session, isA<CommandSessionBrowsing>());
      expect(pane.watched, isFalse);
      expect(pane.statusWatched, isFalse);

      await useCase.dispose();
    });

    test('an action that pops goes back to the pane underneath, and from '
        'the only pane back to the commands', () async {
      final inner = PaneHarness(title: 'Delete Gemma', filter: PaneFilter.none);
      addTearDown(inner.close);
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction([], 'Open', result: PanePush(inner.pane)),
                demoAction(
                  [],
                  'Leave',
                  key: const CharKey('l'),
                  result: const PanePop(),
                ),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      expect(paneOf(useCase).visible.pane, same(inner.pane));

      final deletes = <String>[];
      inner.content.add(
        listing([
          [
            PaneRow(
              id: 'confirm',
              label: 'Delete',
              actions: [
                demoAction(deletes, 'Delete', result: const PanePop()),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'confirm'));
      await settle();
      expect(deletes, ['Delete']);
      final snapshot = paneOf(useCase);
      expect(snapshot.visible.pane, same(pane.pane));
      expect(snapshot.trail, ['Local Models', 'Installed']);
      expect(inner.watched, isFalse);
      expect(pane.watched, isTrue);

      final leave = snapshot.visible.content!.rows.single.actionFor(
        const CharKey('l'),
      )!;
      useCase.runPaneAction(leave);
      await settle();
      expect(useCase.session, isA<CommandSessionBrowsing>());
      expect(pane.watched, isFalse);

      await useCase.dispose();
    });

    test('closing from a pane closes the session', () async {
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction([], 'Use', result: const PaneClose()),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      expect(useCase.session, isA<CommandSessionClosed>());
      expect(pane.watched, isFalse);

      await useCase.dispose();
    });

    test('a command opened from a pane collects, runs, and comes back to '
        'the pane', () async {
      const confirm = ParamKey<bool>('confirm');
      final results = <CommandResult>[
        const CommandRejected('in use'),
        const CommandRan(),
      ];
      var invoked = 0;
      final delete = simpleCommand(
        'Delete Gemma',
        next: (soFar) => soFar.maybe(confirm) == null
            ? const ConfirmParam(key: confirm, label: 'Sure?', danger: true)
            : null,
        invoke: (_) async => results[invoked++],
      );
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction(
                  [],
                  'Delete',
                  key: const CharKey('d'),
                  result: PaneOpenCommand(delete),
                ),
              ],
            ),
          ],
        ]),
      );
      await settle();
      PaneAction deleteAction() => paneOf(
        useCase,
      ).visible.content!.rows.single.actionFor(const CharKey('d'))!;

      useCase.runPaneAction(deleteAction());
      await settle();
      final collecting = collectingOf(useCase);
      expect(collecting.command, same(delete));
      expect(collecting.trail, ['Local Models', 'Installed']);
      expect(collecting.fromPane, isTrue);
      expect(pane.watched, isFalse);

      useCase.back();
      expect(useCase.session, isA<CommandSessionPane>());
      expect(pane.watched, isTrue);

      useCase.runPaneAction(deleteAction());
      await settle();
      useCase.confirm();
      final invoking = useCase.session as CommandSessionInvoking;
      expect(invoking.trail, ['Local Models', 'Installed']);
      expect(invoking.fromPane, isTrue);
      await settle();
      expect(paneOf(useCase).visible.error, 'in use');

      useCase.runPaneAction(deleteAction());
      await settle();
      useCase.confirm();
      await settle();
      expect(useCase.session, isA<CommandSessionPane>());
      expect(paneOf(useCase).visible.error, isNull);
      expect(invoked, 2);

      await useCase.dispose();
    });

    test('a parameterless command opened from a pane runs straight '
        'away', () async {
      var invoked = false;
      final refresh = simpleCommand(
        'Refresh',
        invoke: (_) async {
          invoked = true;
          return const CommandRan();
        },
      );
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction([], 'Refresh', result: PaneOpenCommand(refresh)),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      await settle();
      expect(invoked, isTrue);
      expect(useCase.session, isA<CommandSessionPane>());

      await useCase.dispose();
    });

    test('ending from a pane forgets every pane', () async {
      final useCase = openOn(pane.pane)..end();
      expect(useCase.session, isA<CommandSessionClosed>());
      expect(pane.watched, isFalse);
      expect(pane.statusWatched, isFalse);

      useCase.open();
      expect(useCase.session, isA<CommandSessionBrowsing>());

      await useCase.dispose();
    });

    test('disposing cancels the pane subscriptions', () async {
      await openOn(pane.pane).dispose();
      expect(pane.watched, isFalse);
      expect(pane.statusWatched, isFalse);
    });

    test('a late action result after the session ended is ignored', () async {
      final finish = Completer<PaneActionResult>();
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                PaneAction.primary(label: 'Slow', invoke: () => finish.future),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase
        ..runPaneAction(primaryOf(useCase, 'a'))
        ..end();
      finish.complete(PanePush(PaneHarness().pane));
      await settle();
      expect(useCase.session, isA<CommandSessionClosed>());

      await useCase.dispose();
    });

    test('content and status for a pane that is gone are ignored', () async {
      final inner = PaneHarness(title: 'gemma-4');
      addTearDown(inner.close);
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction([], 'Open', result: PanePush(inner.pane)),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      var published = 0;
      final sub = useCase.sessionStream.skip(1).listen((_) => published++);

      pane.content.add(listing(const []));
      pane.status.add(const PaneStatus(spans: [PaneSpan('late')]));
      pane.status.addError(StateError('late'));
      await settle();
      expect(published, 0, reason: 'the pane underneath is not followed');

      await sub.cancel();
      await useCase.dispose();
    });

    test("a pane stream failure shows in that pane's error band", () async {
      final useCase = openOn(pane.pane);
      pane.content.addError(StateError('catalog unreachable'));
      await settle();
      expect(paneOf(useCase).visible.error, contains('catalog unreachable'));

      useCase.searchPane('x');
      expect(paneOf(useCase).visible.error, isNull);

      pane.status.addError(StateError('disk unreadable'));
      await settle();
      expect(paneOf(useCase).visible.error, contains('disk unreadable'));

      useCase.back();
      expect(browsingOf(useCase).error, isNull);

      await useCase.dispose();
    });

    test('an action runs once at a time', () async {
      final finish = Completer<PaneActionResult>();
      var runs = 0;
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                PaneAction.primary(
                  label: 'Download',
                  invoke: () {
                    runs++;
                    return finish.future;
                  },
                ),
                PaneAction(
                  key: const CharKey('d'),
                  label: 'Delete',
                  invoke: () async {
                    runs++;
                    return const PaneStay();
                  },
                ),
              ],
            ),
          ],
        ]),
      );
      await settle();
      final row = paneOf(useCase).visible.content!.rows.single;

      useCase
        ..runPaneAction(row.actionFor(const PrimaryKey())!)
        ..runPaneAction(row.actionFor(const PrimaryKey())!)
        ..runPaneAction(row.actionFor(const CharKey('d'))!);
      expect(runs, 1);
      expect(paneOf(useCase).visible.pendingAction?.label, 'Download');

      finish.complete(const PaneStay());
      await settle();
      expect(paneOf(useCase).visible.pendingAction, isNull);

      useCase.runPaneAction(row.actionFor(const PrimaryKey())!);
      await settle();
      expect(runs, 2);

      await useCase.dispose();
    });

    test('an action result for a pane that is gone is ignored', () async {
      final inner = PaneHarness(title: 'gemma-4');
      addTearDown(inner.close);
      final finish = Completer<PaneActionResult>();
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction([], 'Open', result: PanePush(inner.pane)),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      inner.content.add(
        listing([
          [
            PaneRow(
              id: 'q4',
              label: 'Q4_K_M',
              actions: [
                PaneAction.primary(
                  label: 'Download',
                  invoke: () => finish.future,
                ),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase
        ..runPaneAction(primaryOf(useCase, 'q4'))
        ..back();

      finish.complete(const PaneRejected('too late'));
      await settle();
      final snapshot = paneOf(useCase);
      expect(snapshot.visible.pane, same(pane.pane));
      expect(snapshot.visible.error, isNull);
      expect(snapshot.visible.pendingAction, isNull);

      await useCase.dispose();
    });

    test('an action result after the pane was reopened is ignored', () async {
      final finish = Completer<PaneActionResult>();
      final installed = simpleCommand(
        'models.installed',
        group: 'Local Models',
        pane: pane.pane,
      );
      final useCase = sessionOf([installed])..activate(installed);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                PaneAction.primary(label: 'Slow', invoke: () => finish.future),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase
        ..runPaneAction(primaryOf(useCase, 'a'))
        ..end()
        ..open()
        ..activate(installed);

      finish.complete(PanePush(PaneHarness().pane));
      await settle();
      final snapshot = paneOf(useCase);
      expect(snapshot.visible.pane, same(pane.pane));
      expect(snapshot.trail, ['Local Models', 'Installed']);
      expect(snapshot.visible.pendingAction, isNull);

      await useCase.dispose();
    });

    test('a pane rejection stays with the pane, and the command list keeps '
        'its own error', () async {
      final installed = simpleCommand(
        'models.installed',
        group: 'Local Models',
        pane: pane.pane,
      );
      final refresh = simpleCommand(
        'models.refresh',
        invoke: (_) async => const CommandRejected('offline'),
      );
      final useCase = sessionOf([installed, refresh])..activate(refresh);
      await settle();
      expect(browsingOf(useCase).error, 'offline');

      useCase.activate(installed);
      expect(paneOf(useCase).visible.error, isNull);

      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction([], 'Use', result: const PaneRejected('busy')),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      expect(paneOf(useCase).visible.error, 'busy');

      useCase.back();
      expect(browsingOf(useCase).error, isNull);

      await useCase.dispose();
    });

    test('an action can open a pane command on top of the pane', () async {
      final inner = PaneHarness(title: 'Downloads');
      addTearDown(inner.close);
      final useCase = openOn(pane.pane);
      pane.content.add(
        listing([
          [
            PaneRow(
              id: 'a',
              label: 'Alpha',
              actions: [
                demoAction(
                  [],
                  'Downloads',
                  result: PaneOpenCommand(
                    simpleCommand('models.downloads', pane: inner.pane),
                  ),
                ),
              ],
            ),
          ],
        ]),
      );
      await settle();
      useCase.runPaneAction(primaryOf(useCase, 'a'));
      await settle();
      final snapshot = paneOf(useCase);
      expect(snapshot.visible.pane, same(inner.pane));
      expect(snapshot.trail, ['Local Models', 'Installed', 'Downloads']);

      await useCase.dispose();
    });
  });
}
