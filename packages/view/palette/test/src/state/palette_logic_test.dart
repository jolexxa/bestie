import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../helpers.dart';
import 'palette_harness.dart';

const _name = ParamKey<String>('name');
const _pick = ParamKey<String>('pick');
const _files = ParamKey<List<String>>('files');
const _sure = ParamKey<bool>('sure');

final Command _one = simpleCommand('a.one', group: 'Alpha');
final Command _two = simpleCommand(
  'a.two',
  group: 'Alpha',
  tier: CommandTier.primary,
);
final Command _three = simpleCommand('b.three', group: 'Beta');

const _nameParam = TextParam(key: _name, label: 'Name');
const _sureParam = ConfirmParam(key: _sure, label: 'Sure?');

final _pickParam = ChoiceParam<String>.fixed(
  key: _pick,
  label: 'Pick',
  options: _pickOptions.cast<Option<String>>(),
);

final _searchParam = ChoiceParam<String>.searchable(
  key: _pick,
  label: 'Pick',
  search: (_) => const Stream.empty(),
);

final _scopedParam = ChoiceParam<String>.scoped(
  key: _pick,
  label: 'Pick',
  chips: const [
    OptionChip(label: 'All'),
    OptionChip(label: 'Fireworks', value: 'fireworks'),
  ],
  listing: (_) => const Stream.empty(),
  initialScope: 'fireworks',
);

final _filesParam = MultiChoiceParam<String>.fixed(
  key: _files,
  label: 'Files',
  options: _fileOptions.cast<Option<String>>(),
);

const _pickOptions = <Option<Object?>>[
  Option(value: 'x', label: 'Ex'),
  Option(value: 'y', label: 'Why'),
  Option(value: 'z', label: 'Zed'),
];

const _fileOptions = <Option<Object?>>[
  Option(value: 'a', label: 'a.md'),
  Option(value: 'b', label: 'b.md'),
  Option(value: 'c', label: 'c.md'),
];

/// A palette already browsing [commands].
Future<Palette> browsingOn(List<Command> commands) async {
  final palette = Palette(SessionHarness());
  await palette.publish(browsing(commands));
  return palette;
}

/// A palette already collecting [param] for the first command.
Future<Palette> collectingOn(
  Param param, {
  List<Option<Object?>> options = const [],
}) async {
  final palette = Palette(SessionHarness());
  await palette.publish(browsing([_one]));
  await palette.publish(
    collecting(command: _one, param: param, options: options),
  );
  return palette;
}

void main() {
  setUpAll(registerPaletteFallbacks);

  group('PaletteLogic', () {
    test(
      'starts closed and opens the session when the overlay shows',
      () async {
        final palette = Palette(SessionHarness());
        await settle();
        expect(palette.state, isA<ClosedState>());

        palette.logic.input(const OpenPalette());
        verify(palette.commands.open).called(1);
        expect(palette.state, isA<ClosedState>());

        await palette.publish(browsing([_one, _two, _three]));
        final state = palette.state as BrowsingState;
        expect(state.rows.map((row) => row.command.id), [
          'a.two',
          'a.one',
          'b.three',
        ]);
        expect(state.selectedIndex, 0);
        expect(state.error, isNull);
        await palette.dispose();
      },
    );

    test(
      'opening adopts a direct session without resetting to browsing',
      () async {
        final harness = SessionHarness();
        final collectingSession = collecting(
          command: _one,
          param: _scopedParam,
        );
        harness.publish(collectingSession);
        final palette = Palette(harness);

        palette.logic.input(const OpenPalette());
        await settle();

        verifyNever(harness.commands.open);
        expect(palette.state, isA<CollectingState>());
        expect(palette.state.session, same(collectingSession));
        expect(
          ((palette.state.session as CommandSessionCollecting).param
                  as ChoiceParam<String>)
              .scope,
          'fireworks',
        );
        await palette.dispose();
      },
    );

    test('opening lands the selection on the first available row', () async {
      final palette = Palette(SessionHarness());
      await palette.publish(
        browsing([_one, _three], unavailable: const {'a.one': 'busy'}),
      );
      expect(palette.state.selectedIndex, 1);
      await palette.dispose();
    });

    test('hiding the overlay ends the session and closes at once', () async {
      final palette = await browsingOn([_one]);
      palette.logic.input(const ClosePalette());
      verify(palette.commands.end).called(1);
      expect(palette.state, isA<ClosedState>());

      await palette.publish(const CommandSessionClosed());
      expect(palette.closeRequests, 0);
      await palette.dispose();
    });

    test('a session that closes itself asks the host to hide', () async {
      final palette = await browsingOn([_one]);
      await palette.publish(const CommandSessionClosed());
      expect(palette.state, isA<ClosedState>());
      expect(palette.closeRequests, 1);
      await palette.dispose();
    });

    test('reopening starts the list over', () async {
      final palette = await browsingOn([_one, _two]);
      palette.logic
        ..input(const QueryChanged('one'))
        ..input(const ClosePalette());
      await palette.publish(const CommandSessionClosed());
      await palette.publish(browsing([_one, _two]));
      expect(palette.state.query, '');
      expect(palette.state.selectedIndex, 0);
      await palette.dispose();
    });

    test('the list follows the session without losing the query', () async {
      final palette = await browsingOn([_one, _two]);
      palette.logic.input(const QueryChanged('one'));
      expect((palette.state as BrowsingState).rows, hasLength(1));

      await palette.publish(
        browsing(
          [_one, _two],
          statuses: {
            'a.one': const CommandStatus([PaneSpan('3')]),
          },
        ),
      );
      final state = palette.state as BrowsingState;
      expect(state.query, 'one');
      expect(state.rows.single.status?.spans.single.text, '3');
      expect(palette.updates, 2);
      await palette.dispose();
    });

    test('query filters and ranks; selection moves and clamps', () async {
      final palette = await browsingOn([_one, _two, _three]);
      palette.logic.input(const QueryChanged('three'));
      final narrowed = palette.state as BrowsingState;
      expect(narrowed.rows.map((row) => row.command.id), ['b.three']);
      expect(narrowed.selectedIndex, 0);

      palette.logic
        ..input(const QueryChanged(''))
        ..input(const MoveSelection(5));
      expect(palette.state.selectedIndex, 2);
      palette.logic.input(const MoveSelection(-9));
      expect(palette.state.selectedIndex, 0);
      expect(palette.moves, [2, 0]);

      palette.logic.input(const QueryChanged('qqqq'));
      expect((palette.state as BrowsingState).rows, isEmpty);
      palette.logic.input(const MoveSelection(1));
      expect(palette.state.selectedIndex, 0);
      await palette.dispose();
    });

    test('a query the field already has changes nothing', () async {
      final palette = await browsingOn([_one]);
      palette.logic
        ..input(const MoveSelection(0))
        ..input(const QueryChanged(''));
      expect(palette.updates, 1);
      await palette.dispose();
    });

    test('activating hands the selected command to the session', () async {
      final palette = await browsingOn([_one, _two]);
      palette.logic
        ..input(const MoveSelection(1))
        ..input(const Activate());
      verify(() => palette.commands.activate(_one)).called(1);
      await palette.dispose();
    });

    test(
      'contextual actions appear without moving the selected command',
      () async {
        final extra = simpleCommand(
          'a.stop',
          group: 'Alpha',
          tier: CommandTier.contextual,
        );
        final commands = [_one, extra, _three];
        final hidden = browsing(
          commands,
          unavailable: const {'a.stop': 'idle'},
        );
        final palette = Palette(SessionHarness());
        await palette.publish(hidden);
        expect(hidden.entries.rows(matching: 'stop'), isEmpty);
        palette.logic.input(const MoveSelection(1));
        await palette.publish(browsing(commands));
        final state = palette.state as BrowsingState;
        expect(state.rows.map((row) => row.command), [_one, extra, _three]);
        expect(state.rows[state.selectedIndex].command, _three);
        await palette.publish(hidden);
        expect(state.selectedIndex, 1);
        await palette.publish(browsing(commands));
        palette.logic.input(const MoveSelection(-1));
        expect(state.rows[state.selectedIndex].command, extra);
        await palette.publish(hidden);
        expect(state.selectedIndex, 0);
        await palette.dispose();
      },
    );

    test('activate ignores empty lists and unavailable commands', () async {
      final palette = Palette(SessionHarness());
      await palette.publish(
        browsing([_one], unavailable: const {'a.one': 'offline'}),
      );
      palette.logic.input(const Activate());
      palette.logic.input(const QueryChanged('qqqq'));
      palette.logic.input(const Activate());
      verifyNever(() => palette.commands.activate(any()));
      await palette.dispose();
    });

    test('request close emits without changing state', () async {
      final palette = await browsingOn([_one]);
      palette.logic.input(const RequestClose());
      expect(palette.closeRequests, 1);
      expect(palette.state, isA<BrowsingState>());
      await palette.dispose();
    });

    test('a rejection reads off the session while browsing', () async {
      final palette = await browsingOn([_one]);
      await palette.publish(browsing([_one], error: 'nope'));
      expect((palette.state as BrowsingState).error, 'nope');
      await palette.dispose();
    });

    test('collecting shows the param, its problem and the trail', () async {
      final palette = await browsingOn([_one]);
      await palette.publish(
        collecting(
          command: _one,
          param: _nameParam,
          problem: 'Required',
          trail: const ['Local Models', 'Installed'],
        ),
      );
      final state = palette.state as CollectingState;
      expect(state.activeCommand, _one);
      expect(state.currentParam, _nameParam);
      expect(state.editError, 'Required');
      expect(state.paneTrail, ['Local Models', 'Installed']);
      expect(state.hasPanes, isTrue);
      expect(state.toggled, isEmpty);
      await palette.dispose();
    });

    test('text and back go straight to the session', () async {
      final palette = await collectingOn(_nameParam);
      palette.logic
        ..input(const SubmitText('moo'))
        ..input(const Back());
      verify(() => palette.commands.submitText('moo')).called(1);
      verify(palette.commands.back).called(1);
      await palette.dispose();
    });

    test('a confirm submits as a confirmation', () async {
      final palette = await collectingOn(_sureParam);
      palette.logic.input(const SubmitChoice());
      verify(palette.commands.confirm).called(1);
      await palette.dispose();
    });

    test('a choice submits the option the query ranks first', () async {
      final palette = await collectingOn(_pickParam, options: _pickOptions);
      palette.logic.input(const OptionQueryChanged('why'));
      final state = palette.state as CollectingState;
      expect(state.visibleOptions.first.option.label, 'Why');
      expect(state.visibleOptions.first.index, 1);
      verifyNever(() => palette.commands.searchOptions(any()));

      palette.logic.input(const SubmitChoice());
      verify(
        () => palette.commands.submitChoice(_pickOptions[1]),
      ).called(1);
      await palette.dispose();
    });

    test('a searchable choice asks the session for each query', () async {
      final palette = await collectingOn(_searchParam, options: _pickOptions);
      palette.logic
        ..input(const OptionQueryChanged('wh'))
        ..input(const OptionQueryChanged('wh'));
      verify(() => palette.commands.searchOptions('wh')).called(1);
      expect((palette.state as CollectingState).visibleOptions, hasLength(3));
      await palette.dispose();
    });

    test('cycling chips wraps and asks the session for the scope', () async {
      final palette = await collectingOn(_scopedParam, options: _pickOptions);
      final state = palette.state as CollectingState;
      expect(state.chipIndex, 1); // hydrated from the param's scope.

      palette.logic
        ..input(const ChipCycled(1))
        ..input(const ChipCycled(1))
        ..input(const ChipCycled(1));
      expect((palette.state as CollectingState).chipIndex, 0);
      verify(() => palette.commands.selectOptionScope(null)).called(2);
      verify(() => palette.commands.selectOptionScope('fireworks')).called(1);
      await palette.dispose();
    });

    test('cycling chips lands the selection back at the top', () async {
      final palette = await collectingOn(_scopedParam, options: _pickOptions);
      palette.logic
        ..input(const MoveSelection(1))
        ..input(const ChipCycled(-1));
      final state = palette.state as CollectingState;
      expect(state.selectedIndex, 0);
      verify(() => palette.commands.selectOptionScope(null)).called(1);
      await palette.dispose();
    });

    test('cycling a chipless param does nothing', () async {
      final palette = await collectingOn(_pickParam, options: _pickOptions);
      palette.logic.input(const ChipCycled(1));
      expect((palette.state as CollectingState).chipIndex, 0);
      verifyNever(() => palette.commands.selectOptionScope(any()));
      await palette.dispose();
    });

    test('a multi-choice toggles and submits the sorted indexes', () async {
      final palette = await collectingOn(_filesParam, options: _fileOptions);
      palette.logic
        ..input(const MoveSelection(2))
        ..input(const ToggleOption())
        ..input(const MoveSelection(-2))
        ..input(const ToggleOption())
        ..input(const SubmitChoice());
      expect((palette.state as CollectingState).toggled, {0, 2});
      verify(() => palette.commands.submitChoices([0, 2])).called(1);

      palette.logic.input(const ToggleOption());
      expect((palette.state as CollectingState).toggled, {2});
      await palette.dispose();
    });

    test('toggle and choice submissions no-op on mismatched params', () async {
      final palette = await collectingOn(_nameParam);
      palette.logic
        ..input(const ToggleOption())
        ..input(const SubmitChoice());
      verifyNever(() => palette.commands.submitChoice(any()));
      verifyNever(() => palette.commands.submitChoices(any()));
      verifyNever(palette.commands.confirm);

      await palette.publish(collecting(command: _one, param: _filesParam));
      palette.logic.input(const ToggleOption());
      expect((palette.state as CollectingState).toggled, isEmpty);

      await palette.publish(collecting(command: _one, param: _pickParam));
      palette.logic.input(const SubmitChoice());
      verifyNever(() => palette.commands.submitChoice(any()));
      await palette.dispose();
    });

    test('selection moves and clamps over the visible options', () async {
      final palette = await collectingOn(_pickParam, options: _pickOptions);
      palette.logic.input(const MoveSelection(9));
      expect(palette.state.selectedIndex, 2);
      palette.logic.input(const MoveSelection(-9));
      expect(palette.state.selectedIndex, 0);
      expect(palette.moves, [2, 0]);

      await palette.publish(collecting(command: _one, param: _pickParam));
      palette.logic.input(const MoveSelection(1));
      expect(palette.state.selectedIndex, 0);
      await palette.dispose();
    });

    test('a new param starts its picker over', () async {
      final palette = await collectingOn(_pickParam, options: _pickOptions);
      palette.logic
        ..input(const OptionQueryChanged('why'))
        ..input(const MoveSelection(1));
      await palette.publish(
        collecting(command: _one, param: _filesParam, options: _fileOptions),
      );
      final state = palette.state as CollectingState;
      expect(state.selectedIndex, 0);
      expect(state.visibleOptions, hasLength(3));
      await palette.dispose();
    });

    test('new options prune toggles and clamp the selection', () async {
      final palette = await collectingOn(_filesParam, options: _fileOptions);
      palette.logic
        ..input(const ToggleOption())
        ..input(const MoveSelection(2))
        ..input(const ToggleOption());
      await palette.publish(
        collecting(
          command: _one,
          param: _filesParam,
          options: _fileOptions.take(2).toList(),
        ),
      );
      final state = palette.state as CollectingState;
      expect(state.toggled, {0});
      expect(state.selectedIndex, 1);

      await palette.publish(collecting(command: _one, param: _filesParam));
      expect(palette.state.selectedIndex, 1);
      await palette.dispose();
    });

    test('a problem on the same param keeps the picker as it was', () async {
      final palette = await collectingOn(_filesParam, options: _fileOptions);
      palette.logic
        ..input(const MoveSelection(1))
        ..input(const ToggleOption());
      await palette.publish(
        collecting(
          command: _one,
          param: _filesParam,
          options: _fileOptions,
          problem: 'Pick at least 2',
        ),
      );
      final state = palette.state as CollectingState;
      expect(state.selectedIndex, 1);
      expect(state.toggled, {1});
      expect(state.editError, 'Pick at least 2');
      await palette.dispose();
    });

    test('invoking shows what the command says it is doing', () async {
      final palette = await browsingOn([_one]);
      await palette.publish(invoking(_one, running: 'Fetching…'));
      final state = palette.state as InvokingState;
      expect(state.running, 'Fetching…');
      expect(state.hasPanes, isFalse);

      await palette.publish(invoking(_one, trail: const ['Local Models']));
      expect((palette.state as InvokingState).running, isNull);
      expect(palette.state.hasPanes, isTrue);
      await palette.dispose();
    });

    test('stopping lets go of the session', () async {
      final palette = await browsingOn([_one]);
      expect(palette.harness.sessions.hasListener, isTrue);
      palette.logic.stop();
      expect(palette.harness.sessions.hasListener, isFalse);
      await palette.dispose();
    });
  });

  group('PaletteRow layout', () {
    test('groups keep contribution order, primary first, unavailable last', () {
      final entries = browsing(
        [
          _one,
          _three,
          _two,
          simpleCommand('a.four', group: 'Alpha'),
        ],
        unavailable: const {'a.one': 'busy'},
      ).entries;
      expect(entries.rows().map((row) => row.command.id), [
        'a.two',
        'a.four',
        'a.one',
        'b.three',
      ]);
      expect(entries.rows(matching: 'beta').map((row) => row.command.id), [
        'b.three',
      ]);
      expect(entries.rows().firstAvailable, 0);
      expect(entries.rows(matching: 'a.one').firstAvailable, 0);
    });

    test('finds a command by its keywords alone', () {
      final entries = browsing([
        _one,
        simpleCommand(
          'chat.effort',
          title: 'Reasoning effort',
          keywords: 'think thinking',
        ),
      ]).entries;
      expect(entries.rows(matching: 'think').map((row) => row.command.id), [
        'chat.effort',
      ]);
    });
  });
}
