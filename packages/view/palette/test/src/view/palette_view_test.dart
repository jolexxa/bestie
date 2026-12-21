import 'dart:async';

import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:blocterm/blocterm.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import '../helpers.dart';

extension on NoctermTester {
  Future<void> settle() async {
    await Future<void>.delayed(Duration.zero);
    await pump();
    await pump();
  }
}

/// The palette over a published session, with the overlay stream and close
/// requests in the test's hands.
final class PaletteHarness {
  PaletteHarness() {
    addTearDown(open.close);
    addTearDown(session.close);
  }

  final session = SessionHarness();
  final open = StreamController<AppOverlay>.broadcast();
  int closeRequests = 0;

  MockCommandsUseCase get commands => session.commands;

  Future<void> pump(NoctermTester tester) => tester.pumpComponent(
    RepositoryProvider<CommandsUseCase>.value(
      value: commands,
      child: PaletteComponent(
        overlayChanges: open.stream,
        onCloseRequested: () => closeRequests++,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: AppTheme(
            data: appThemeDefault,
            child: const PalettePageView(),
          ),
        ),
      ),
    ),
  );

  /// Shows the palette and lists [commands].
  Future<void> show(NoctermTester tester, CommandSessionBrowsing list) async {
    await pump(tester);
    open.add(AppOverlay.palette);
    await tester.settle();
    session.publish(list);
    await tester.settle();
  }
}

void main() {
  setUpAll(registerPaletteFallbacks);

  test('opens from the router stream, lists and gates commands', () async {
    final palette = PaletteHarness();
    final stopJobs = simpleCommand(
      'tools.stopJobs',
      group: 'Tools',
      description: 'Cancel every job',
    );
    final download = simpleCommand(
      'models.download',
      group: 'Models',
      description: 'Fetch a model',
    );

    await testNocterm('palette browse', (tester) async {
      await palette.pump(tester);
      expect(tester.terminalState.getText(), isNot(contains('tools.stopJobs')));

      palette.open.add(AppOverlay.palette);
      await tester.settle();
      verify(palette.commands.open).called(1);
      palette.session.publish(
        browsing(
          [
            stopJobs,
            download,
          ],
          unavailable: const {'models.download': 'offline'},
        ),
      );
      await tester.settle();
      final text = tester.terminalState.getText();
      expect(text, contains('tools.stopJobs'));
      expect(text, contains('Cancel every job'));
      expect(text, contains('models.download'));
      expect(text, contains('offline'));
      expect(text, isNot(contains('Fetch a model')));

      // Filtering to garbage empties the list.
      await tester.enterText('qqqq');
      await tester.settle();
      expect(tester.terminalState.getText(), contains('No matching commands.'));

      for (var count = 0; count < 4; count++) {
        await tester.sendBackspace();
      }
      await tester.settle();

      // Escape requests close.
      await tester.sendEscape();
      await tester.settle();
      expect(palette.closeRequests, 1);

      // Enter hands the selected (available) command to the session, and
      // the session closing itself requests close too.
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.activate(stopJobs)).called(1);
      palette.session.publish(const CommandSessionClosed());
      await tester.settle();
      expect(palette.closeRequests, 2);

      // The router hiding the palette ends the session.
      palette.open.add(AppOverlay.none);
      await tester.settle();
      verify(palette.commands.end).called(1);
      expect(
        tester.terminalState.getText(),
        isNot(contains('tools.stopJobs')),
      );
    });
  });

  test('primary commands lead, unavailable commands sink', () async {
    final palette = PaletteHarness();
    final list = browsing(
      [
        simpleCommand('z.normal', description: 'Plain'),
        simpleCommand('y.gated'),
        simpleCommand(
          'a.key',
          tier: CommandTier.primary,
          description: 'Key',
          glyph: '◆',
          shortcut: 'Ctrl+K',
        ),
        simpleCommand('b.key', tier: CommandTier.primary, description: 'Key'),
      ],
      unavailable: const {'y.gated': 'busy'},
    );

    await testNocterm('palette ranking', (tester) async {
      await palette.show(tester, list);

      final text = tester.terminalState.getText();
      expect(text.indexOf('a.key'), lessThan(text.indexOf('z.normal')));
      expect(text.indexOf('z.normal'), lessThan(text.indexOf('y.gated')));
      expect(text.indexOf('y.gated'), lessThan(text.indexOf('busy')));
      // Border row 0, padded header rows 1-3, a blank row 4, the group
      // header on row 5, then two-row commands from row 6: the selected
      // primary row, an idle primary row, a plain row. Titles start after
      // the two-cell cursor gutter and the two-cell glyph column.
      final header = tester.terminalState.getCellAt(11, 5);
      expect(header?.char, 'T');
      expect(header?.style.color, appThemeDefault.muted);
      expect(tester.terminalState.getCellAt(16, 5)?.char, '─');
      final glyph = tester.terminalState.getCellAt(11, 6);
      expect(glyph?.char, '◆');
      expect(glyph?.style.color, appThemeDefault.primary);
      final selected = tester.terminalState.getCellAt(13, 6);
      expect(selected?.char, 'a');
      expect(selected?.style.color, appThemeDefault.onBackground);
      expect(
        selected?.style.backgroundColor,
        appThemeDefault.primaryTintSelected,
      );
      // The shortcut chip ends a cell short of the scrollbar rail, muted,
      // and no group tag rides along while the header names the group.
      final shortcut = tester.terminalState.getCellAt(68, 6);
      expect(shortcut?.char, 'K');
      expect(shortcut?.style.color, appThemeDefault.muted);
      expect(text.indexOf('Test'), text.lastIndexOf('Test'));
      final idle = tester.terminalState.getCellAt(13, 8);
      expect(idle?.style.color, appThemeDefault.primary);
      expect(idle?.style.backgroundColor, appThemeDefault.primaryTint);
      final plain = tester.terminalState.getCellAt(13, 10);
      expect(plain?.style.color, appThemeDefault.onSurface);
      expect(plain?.style.backgroundColor, isNot(appThemeDefault.primaryTint));
      expect(
        tester.terminalState.getCellAt(9, 1)?.style.backgroundColor,
        appThemeDefault.surface,
      );

      // Typing filters the list without disturbing it: the header still
      // opens the group and no group tag rides along on a row.
      await tester.enterText('key');
      await tester.settle();
      final filtered = tester.terminalState.getText();
      expect(filtered, isNot(contains('z.normal')));
      expect(tester.terminalState.getCellAt(11, 5)?.char, 'T');
      expect(tester.terminalState.getCellAt(13, 6)?.char, 'a');
      expect(filtered.indexOf('Test'), filtered.lastIndexOf('Test'));
      final chip = tester.terminalState.getCellAt(68, 6);
      expect(chip?.char, 'K');
      expect(chip?.style.color, appThemeDefault.muted);
    });
  });

  test('command rows show live statuses beside their titles', () async {
    final palette = PaletteHarness();
    final commands = [
      simpleCommand(
        'models.installed',
        title: 'Installed models',
        group: 'Local Models',
        glyph: '▤',
        tier: CommandTier.primary,
        description: 'Manage installed and downloading models',
      ),
      simpleCommand(
        'models.download',
        title: 'Download models',
        group: 'Local Models',
        glyph: '↓',
        description: 'Search Hugging Face for GGUFs',
      ),
      simpleCommand(
        'models.stop',
        title: 'Stop local server',
        group: 'Local Models',
        glyph: '⏻',
        description: 'Unload the model, free its memory and stop',
      ),
      simpleCommand(
        'tools.stopJobs',
        title: 'Stop jobs',
        group: 'Tools',
        glyph: '■',
        description: 'Cancel every job',
        shortcut: 'Ctrl+K',
      ),
    ];
    const gated = {'models.stop': 'turn in progress'};
    CommandSessionBrowsing listed({
      CommandStatus? downloads,
      CommandStatus? server,
    }) => browsing(
      commands,
      unavailable: gated,
      statuses: {
        'models.installed': ?downloads,
        'models.stop': ?server,
      },
    );

    await testNocterm('palette statuses', (tester) async {
      await palette.show(tester, listed());

      String line(String containing) => tester.terminalState
          .getText()
          .split('\n')
          .firstWhere((line) => line.contains(containing));

      expect(line('Installed models'), isNot(contains('↓ 2')));
      palette.session.publish(
        listed(
          downloads: const CommandStatus([
            PaneSpan('↓ 2 · 48%', PaneTone.info),
          ], progress: .48),
          server: const CommandStatus([
            PaneSpan('● Qwen3 1.7B ready', PaneTone.success),
          ]),
        ),
      );
      await tester.settle();

      // The status ends at the bar, which ends a cell short of the
      // scrollbar rail where shortcuts do.
      final installed = line('Installed models');
      expect(installed, contains('↓ 2 · 48% ▕██░░░'));
      final row = tester.terminalState.getText().split('\n').indexOf(installed);
      final percent = installed.indexOf('48%');
      expect(
        tester.terminalState.getCellAt(percent, row)?.style.color,
        appThemeDefault.info.text,
      );
      expect(tester.terminalState.getCellAt(68, row)?.char, '░');
      expect(
        tester.terminalState.getCellAt(64, row)?.style.color,
        appThemeDefault.loading,
      );

      // An unavailable command still shows its status, and its reason.
      final ready = line('Stop local server');
      expect(ready, contains('● Qwen3 1.7B ready'));
      expect(ready.trimRight(), endsWith('ready ││'));
      final readyRow = tester.terminalState
          .getText()
          .split('\n')
          .indexOf(ready);
      expect(
        tester.terminalState.getCellAt(68, readyRow)?.style.color,
        appThemeDefault.success.text,
      );
      expect(tester.terminalState.getText(), contains('turn in progress'));
      expect(line('Stop jobs'), contains('Ctrl+K'));

      palette.session.publish(
        listed(
          server: const CommandStatus([
            PaneSpan('◑ loading Qwen3 1.7B 62%', PaneTone.loading),
          ]),
        ),
      );
      await tester.settle();
      expect(line('Stop local server'), contains('◑ loading Qwen3 1.7B 62%'));

      // A status too long for the room left ellipsizes and leaves the bar
      // and title whole.
      palette.session.publish(
        listed(
          server: const CommandStatus([
            PaneSpan('◑ loading ', PaneTone.loading),
            PaneSpan('Qwen3-Coder-30B-A3B-Instruct-1M 62%', PaneTone.emphasis),
          ]),
          downloads: const CommandStatus([
            PaneSpan('↓ 12 downloads · 7% of 210 GB in flight', PaneTone.info),
          ], progress: .07),
        ),
      );
      await tester.settle();
      final long = line('Stop local server');
      expect(long, contains('Stop local server  ◑ loading Qwen3-Coder'));
      expect(long, contains('…'));
      expect(long, isNot(contains('62%')));
      expect(long.trimRight(), endsWith('… ││'));
      final busy = line('Installed models');
      expect(busy, contains('Installed models  ↓ 12 downloads'));
      expect(busy, contains('… ▕'));
      expect(busy, contains('▕░░░░░'));

      // Clearing the status empties the slot.
      palette.session.publish(listed());
      await tester.settle();
      expect(line('Installed models'), isNot(contains('↓')));
    });
  });

  test('a status and a shortcut share the row end', () async {
    final palette = PaletteHarness();
    final list = browsing(
      [
        simpleCommand(
          'tools.stopJobs',
          title: 'Stop jobs',
          group: 'Tools',
          shortcut: 'Ctrl+K',
        ),
      ],
      statuses: const {
        'tools.stopJobs': CommandStatus([PaneSpan('2 running', PaneTone.info)]),
      },
    );

    await testNocterm('palette status with shortcut', (tester) async {
      await palette.show(tester, list);
      expect(tester.terminalState.getText(), contains('2 running  Ctrl+K'));
    });
  });

  test('unavailable commands cannot be run and rejections surface', () async {
    final palette = PaletteHarness();
    final rejects = simpleCommand('a.rejects');
    final gated = simpleCommand('b.gated');
    CommandSessionBrowsing listed({String? error}) => browsing(
      [rejects, gated],
      unavailable: const {'b.gated': 'busy'},
      error: error,
    );

    await testNocterm('palette gating', (tester) async {
      await palette.show(tester, listed());

      await tester.sendArrowDown();
      await tester.sendEnter();
      await tester.settle();
      verifyNever(() => palette.commands.activate(any()));

      await tester.sendArrowUp();
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.activate(rejects)).called(1);
      palette.session.publish(listed(error: 'stale'));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('⚠ stale'));
    });
  });

  test('collects text and number params through pickers', () async {
    final palette = PaletteHarness();
    const name = ParamKey<String>('name');
    const threads = ParamKey<int>('threads');
    const scale = ParamKey<double>('scale');
    const budget = ParamKey<num>('budget');
    const free = ParamKey<num>('free');
    final rename = simpleCommand('models.rename');
    final nameParam = TextParam(
      key: name,
      label: 'Name',
      hint: 'model name',
      validate: (value) => value.isEmpty ? 'required' : null,
    );
    const threadsParam = NumberParam<int>(
      key: threads,
      label: 'Threads',
      min: 1,
      max: 32,
    );
    const scaleParam = NumberParam<double>(key: scale, label: 'Scale', min: 0);
    const budgetParam = NumberParam<num>(key: budget, label: 'Budget', max: 9);
    const freeParam = NumberParam<num>(key: free, label: 'Free');
    CommandSessionCollecting step(Param param, {String? problem}) =>
        collecting(command: rename, param: param, problem: problem);

    await testNocterm('palette text/number pickers', (tester) async {
      await palette.show(tester, browsing([rename]));

      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.activate(rename)).called(1);
      palette.session.publish(step(nameParam));
      await tester.settle();
      var text = tester.terminalState.getText();
      expect(text, contains('models.rename › Name'));
      expect(text, contains('model name'));

      // A refused value keeps the step and shows the problem.
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitText('')).called(1);
      palette.session.publish(step(nameParam, problem: 'required'));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('⚠ required'));

      await tester.enterText('bessie');
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitText('bessie')).called(1);
      palette.session.publish(step(threadsParam));
      await tester.settle();
      text = tester.terminalState.getText();
      expect(text, contains('models.rename › Threads'));
      expect(text, contains('1 – 32'));

      // Esc steps back one param, and the field starts empty again.
      await tester.sendEscape();
      await tester.settle();
      verify(palette.commands.back).called(1);
      palette.session.publish(step(nameParam));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('models.rename › Name'));
      expect(tester.terminalState.getText(), isNot(contains('bessie')));
      await tester.enterText('bessie');
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitText('bessie')).called(1);
      palette.session.publish(step(threadsParam));
      await tester.settle();

      await tester.enterText('8');
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitText('8')).called(1);
      palette.session.publish(step(scaleParam));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('≥ 0'));

      await tester.enterText('1.5');
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitText('1.5')).called(1);
      palette.session.publish(step(budgetParam));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('≤ 9'));

      await tester.enterText('3');
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitText('3')).called(1);
      palette.session.publish(step(freeParam));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('models.rename › Free'));

      await tester.enterText('7');
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitText('7')).called(1);
    });
  });

  test('collects dependent choice and multi-choice params', () async {
    final palette = PaletteHarness();
    const model = ParamKey<String>('model');
    const files = ParamKey<List<String>>('files');
    final download = simpleCommand('models.download');
    const llama = Option(value: 'llama', label: 'Llama', detail: 'Meta');
    const mistral = Option(value: 'mistral', label: 'Mistral');
    final modelParam = ChoiceParam<String>.fixed(
      key: model,
      label: 'Model',
      options: const [llama, mistral],
    );
    const fileA = Option(value: 'a', label: 'a.md');
    const fileB = Option(value: 'b', label: 'b.md');
    final filesParam = MultiChoiceParam<String>.fixed(
      key: files,
      label: 'Files for mistral',
      min: 1,
      options: const [fileA, fileB],
    );

    await testNocterm('palette choice pickers', (tester) async {
      await palette.show(tester, browsing([download]));

      await tester.sendEnter();
      await tester.settle();
      palette.session.publish(
        collecting(
          command: download,
          param: modelParam,
          options: const [llama, mistral],
        ),
      );
      await tester.settle();
      var text = tester.terminalState.getText();
      expect(text, contains('models.download › Model'));
      expect(text, contains('Llama'));
      expect(text, contains('Meta'));
      expect(text, contains('Mistral'));

      await tester.enterText('mis');
      await tester.settle();
      expect(tester.terminalState.getText(), isNot(contains('Llama')));

      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitChoice(mistral)).called(1);
      palette.session.publish(
        collecting(
          command: download,
          param: filesParam,
          options: const [fileA, fileB],
        ),
      );
      await tester.settle();
      text = tester.terminalState.getText();
      expect(text, contains('Files for mistral'));
      expect(text, contains('[ ]'));

      // Enter without any toggles is offered as is, and the session's
      // refusal shows.
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitChoices([])).called(1);
      palette.session.publish(
        collecting(
          command: download,
          param: filesParam,
          options: const [fileA, fileB],
          problem: 'Pick at least 1',
        ),
      );
      await tester.settle();
      expect(tester.terminalState.getText(), contains('⚠ Pick at least 1'));

      await tester.sendKey(LogicalKey.space);
      await tester.settle();
      expect(tester.terminalState.getText(), contains('[x]'));

      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitChoices([0])).called(1);
    });
  });

  test(
    'confirm picker renders, backs out on Esc, and fires on Enter',
    () async {
      final palette = PaletteHarness();
      const confirm = ParamKey<bool>('confirm');
      final delete = simpleCommand('models.delete', group: 'Models');
      const confirmParam = ConfirmParam(
        key: confirm,
        label: 'Delete Bessie?',
        danger: true,
      );
      final confirming = collecting(command: delete, param: confirmParam);

      await testNocterm('palette confirm picker', (tester) async {
        await palette.show(tester, browsing([delete]));

        await tester.sendEnter();
        await tester.settle();
        palette.session.publish(confirming);
        await tester.settle();
        final text = tester.terminalState.getText();
        expect(text, contains('models.delete › Delete Bessie?'));
        expect(text, contains('Enter Confirm   Esc Cancel'));

        // Esc backs out of the confirm without confirming.
        await tester.sendEscape();
        await tester.settle();
        verify(palette.commands.back).called(1);
        verifyNever(palette.commands.confirm);
        palette.session.publish(browsing([delete]));
        await tester.settle();
        expect(tester.terminalState.getText(), contains('models.delete'));

        // Enter confirms.
        await tester.sendEnter();
        await tester.settle();
        palette.session.publish(confirming);
        await tester.settle();
        await tester.sendEnter();
        await tester.settle();
        verify(palette.commands.confirm).called(1);
      });
    },
  );

  test('mouse selects and activates command rows', () async {
    final palette = PaletteHarness();
    final first = simpleCommand('a.first');
    final second = simpleCommand('b.second');

    await testNocterm('palette mouse rows', (tester) async {
      await palette.show(tester, browsing([first, second]));

      // The card fills the 24-row test terminal: the padded query header
      // takes rows 1-3, a blank row and the group header rows 4-5, then
      // two-row commands from row 6, so the second title sits on row 8.
      await tester.tap(20, 8);
      await tester.settle();
      verifyNever(() => palette.commands.activate(any()));

      await tester.tap(20, 8);
      await tester.tap(20, 8);
      await tester.settle();
      verify(() => palette.commands.activate(second)).called(1);

      // Closing with a typed query clears the field for next open.
      await tester.enterText('abc');
      await tester.settle();
      palette.open.add(AppOverlay.none);
      await tester.settle();
      palette.session.publish(const CommandSessionClosed());
      await tester.settle();
      palette.open.add(AppOverlay.palette);
      await tester.settle();
      palette.session.publish(browsing([first, second]));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('a.first'));
    });
  });

  test(
    'a searchable choice invites a search and lists what it finds',
    () async {
      final palette = PaletteHarness();
      const find = ParamKey<String>('find');
      final search = simpleCommand('c.search');
      const found = Option(value: 'one', label: 'Found one');
      final findParam = ChoiceParam<String>.searchable(
        key: find,
        label: 'Find',
        search: (query) => Stream.value(const [found]),
      );

      await testNocterm('palette searchable choice', (tester) async {
        await palette.show(tester, browsing([search]));
        await tester.sendEnter();
        await tester.settle();
        palette.session.publish(
          collecting(command: search, param: findParam, options: const [found]),
        );
        await tester.settle();

        expect(tester.terminalState, containsText('Search…'));
        expect(tester.terminalState, containsText('Found one'));

        // Typing asks the session to search rather than narrowing here.
        await tester.enterText('x');
        await tester.settle();
        verify(() => palette.commands.searchOptions('x')).called(1);
        expect(tester.terminalState, containsText('Found one'));
      });
    },
  );

  test('mouse and arrows drive the option pickers', () async {
    final palette = PaletteHarness();
    const pick = ParamKey<String>('pick');
    const extras = ParamKey<List<String>>('extras');
    final pickers = simpleCommand('c.pickers');
    const one = Option(value: 'one', label: 'One');
    const two = Option(value: 'two', label: 'Two');
    final pickParam = ChoiceParam<String>.fixed(
      key: pick,
      label: 'Pick',
      options: const [one, two],
    );
    const ex = Option(value: 'x', label: 'Ex');
    const why = Option(value: 'y', label: 'Why');
    final extrasParam = MultiChoiceParam<String>.fixed(
      key: extras,
      label: 'Extras',
      options: const [ex, why],
    );

    await testNocterm('palette mouse pickers', (tester) async {
      await palette.show(tester, browsing([pickers]));
      await tester.sendEnter();
      await tester.settle();
      palette.session.publish(
        collecting(
          command: pickers,
          param: pickParam,
          options: const [one, two],
        ),
      );
      await tester.settle();

      // Choice picker: padded header (title row 2, filter row 3) ends on
      // row 4; options are one row each from row 5.
      await tester.sendArrowDown();
      await tester.sendArrowUp();
      await tester.settle();
      await tester.tap(20, 6);
      await tester.tap(20, 6);
      await tester.settle();
      verify(() => palette.commands.submitChoice(two)).called(1);
      palette.session.publish(
        collecting(
          command: pickers,
          param: extrasParam,
          options: const [ex, why],
        ),
      );
      await tester.settle();
      expect(tester.terminalState.getText(), contains('Extras'));

      // Multi picker: padded header (title row 2) ends on row 3; options
      // from row 4; double-click toggles.
      await tester.tap(20, 4);
      await tester.tap(20, 4);
      await tester.settle();
      expect(tester.terminalState.getText(), contains('[x]'));
      await tester.sendEnter();
      await tester.settle();
      verify(() => palette.commands.submitChoices([0])).called(1);
    });
  });

  test('a choice param with no options reports it', () async {
    final palette = PaletteHarness();
    const pick = ParamKey<String>('pick');
    final empty = simpleCommand('d.empty');
    final pickParam = ChoiceParam<String>(
      key: pick,
      label: 'Pick',
      filter: const NoFilter(),
      options: Stream.value(const []),
    );

    await testNocterm('palette empty options', (tester) async {
      await palette.show(tester, browsing([empty]));
      await tester.sendEnter();
      await tester.settle();
      palette.session.publish(collecting(command: empty, param: pickParam));
      await tester.settle();

      expect(tester.terminalState.getText(), contains('No options.'));

      // Enter has nothing to select; Esc returns to browsing.
      await tester.sendEnter();
      await tester.settle();
      verifyNever(() => palette.commands.submitChoice(any()));
      expect(tester.terminalState.getText(), contains('No options.'));
      await tester.sendEscape();
      await tester.settle();
      verify(palette.commands.back).called(1);
      palette.session.publish(browsing([empty]));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('d.empty'));
    });
  });

  test('narrow scope lists mark the hidden chips', () async {
    await testNocterm('clipped scopes', (tester) async {
      await tester.pumpComponent(
        AppTheme(
          data: appThemeDefault,
          child: OptionChipBar(
            chips: const [
              OptionChip(label: 'All'),
              OptionChip(label: 'Long provider name'),
            ],
            selected: 0,
            width: 12,
            onSelect: (_) {},
          ),
        ),
      );
      expect(tester.terminalState.getText(), contains('…'));
    });
  });

  test('scope chips render, cycle on Tab, and re-list per scope', () async {
    final palette = PaletteHarness();
    const pick = ParamKey<String>('pick');
    final scoped = simpleCommand('c.scoped');
    const all = Option(value: 'a', label: 'All Mine');
    final scopedParam = ChoiceParam<String>.scoped(
      key: pick,
      label: 'Pick',
      chips: const [
        OptionChip(label: 'All'),
        OptionChip(label: 'Fireworks', value: 'fireworks'),
      ],
      listing: (_) => Stream.value(const [all]),
      initialScope: 'fireworks',
    );

    await testNocterm('palette scope chips', (tester) async {
      await palette.show(tester, browsing([scoped]));
      await tester.sendEnter();
      await tester.settle();
      final picking = collecting(
        command: scoped,
        param: scopedParam,
        options: const [all],
      );
      expect(paletteHintsFor(picking).first.label, 'Scope');
      palette.session.publish(picking);
      await tester.settle();

      // Both chips show with the hydrated one lit; the listing is there.
      expect(tester.terminalState.getText(), contains('All'));
      expect(tester.terminalState.getText(), contains('Fireworks'));

      // Tab cycles forward, Shift+Tab back; each asks the session to
      // re-list under the scope it landed on.
      await tester.sendKeyEvent(
        const KeyboardEvent(logicalKey: LogicalKey.tab),
      );
      await tester.settle();
      verify(() => palette.commands.selectOptionScope(null)).called(1);

      await tester.sendKeyEvent(
        const KeyboardEvent(
          logicalKey: LogicalKey.tab,
          modifiers: ModifierKeys(shift: true),
        ),
      );
      await tester.settle();
      verify(() => palette.commands.selectOptionScope('fireworks')).called(1);

      final lines = tester.terminalState.getText().split('\n');
      final row = lines.indexWhere((line) => line.contains('Fireworks'));
      await tester.tap(lines[row].indexOf('All') + 1, row);
      await tester.settle();
      verify(() => palette.commands.selectOptionScope(null)).called(1);
    });
  });

  test("shows a command's own words while it runs, when it has them", () async {
    final palette = PaletteHarness();
    final slow = simpleCommand('a.slow');

    await testNocterm('palette invoking with words', (tester) async {
      await palette.show(tester, browsing([slow]));

      await tester.sendEnter();
      await tester.settle();
      palette.session.publish(
        invoking(slow, running: 'Resetting. Please be patient.'),
      );
      await tester.settle();
      expect(
        tester.terminalState.getText(),
        contains('Resetting. Please be patient.'),
      );
      expect(tester.terminalState.getText(), isNot(contains('Running…')));

      palette.session.publish(const CommandSessionClosed());
      await tester.settle();
      await tester.pumpComponent(const SizedBox());
    });
  });

  test('shows progress while a command runs', () async {
    final palette = PaletteHarness();
    final slow = simpleCommand('a.slow');

    await testNocterm('palette invoking', (tester) async {
      await palette.show(tester, browsing([slow]));

      await tester.sendEnter();
      await tester.settle();
      palette.session.publish(invoking(slow));
      await tester.settle();
      expect(tester.terminalState.getText(), contains('Running…'));

      palette.session.publish(const CommandSessionClosed());
      await tester.settle();
      expect(tester.terminalState.getText(), isNot(contains('Running…')));
      expect(palette.closeRequests, 1);

      // Swap the tree out to exercise unmount/dispose.
      await tester.pumpComponent(const SizedBox());
    });
  });
}
