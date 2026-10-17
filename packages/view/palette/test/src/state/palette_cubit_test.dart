import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:bestie_palette_view/bestie_palette_view.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  setUpAll(registerPaletteFallbacks);

  group('PaletteCubit', () {
    test('forwards inputs and surfaces outputs through callbacks', () async {
      final harness = SessionHarness();
      final command = simpleCommand('a.one');
      var closeRequests = 0;
      final moves = <int>[];
      final cubit = PaletteCubit(commands: harness.commands)
        ..onCloseRequested = () {
          closeRequests++;
        }
        ..onCursorMoved = moves.add;
      expect(cubit.state, isA<ClosedState>());

      cubit.openSession();
      verify(harness.commands.open).called(1);
      harness.publish(browsing([command, simpleCommand('a.two')]));
      await settle();
      expect(cubit.state, isA<BrowsingState>());

      cubit.moveSelection(1);
      expect(moves, [1]);

      cubit.queryChanged('a.one');
      expect((cubit.state as BrowsingState).rows.single.command, command);

      cubit.activate();
      verify(() => harness.commands.activate(command)).called(1);

      harness.publish(
        collecting(
          command: command,
          param: const TextParam(key: ParamKey<String>('name'), label: 'Name'),
        ),
      );
      await settle();
      expect(cubit.state, isA<CollectingState>());

      cubit
        ..submitText('moo')
        ..back();
      verify(() => harness.commands.submitText('moo')).called(1);
      verify(harness.commands.back).called(1);

      harness.publish(const CommandSessionClosed());
      await settle();
      expect(closeRequests, 1);
      expect(cubit.state, isA<ClosedState>());

      cubit.closeSession();
      verify(harness.commands.end).called(1);
      await cubit.close();
      await harness.close();
    });

    test('forwards picker inputs', () async {
      final harness = SessionHarness();
      final command = simpleCommand('a.pickers');
      const options = [
        Option<String>(value: 'x', label: 'Ex'),
        Option<String>(value: 'y', label: 'Why'),
      ];
      final cubit = PaletteCubit(commands: harness.commands);
      harness.publish(browsing([command]));
      await settle();
      harness.publish(
        collecting(
          command: command,
          param: ChoiceParam<String>.fixed(
            key: const ParamKey<String>('pick'),
            label: 'Pick',
            options: options,
          ),
          options: options,
        ),
      );
      await settle();

      cubit
        ..optionQueryChanged('why')
        ..submitChoice();
      verify(() => harness.commands.submitChoice(options[1])).called(1);

      harness.publish(
        collecting(
          command: command,
          param: MultiChoiceParam<String>.fixed(
            key: const ParamKey<List<String>>('files'),
            label: 'Files',
            options: options,
          ),
          options: options,
        ),
      );
      await settle();
      cubit
        ..toggleOption()
        ..submitChoice();
      verify(() => harness.commands.submitChoices([0])).called(1);
      await cubit.close();
      await harness.close();
    });

    test('forwards pane keys and asks for close', () async {
      final harness = SessionHarness();
      final runs = <String>[];
      final action = demoAction(runs, 'Delete', key: const CharKey('d'));
      final cubit = PaletteCubit(commands: harness.commands);
      harness.publish(browsing([simpleCommand('models.installed')]));
      await settle();
      harness.publish(
        paneSession([
          paneSnapshot(
            id: 1,
            pane: mockPane(),
            content: listing([
              [
                PaneRow(id: 'a', label: 'a', actions: [action]),
              ],
            ]),
          ),
        ]),
      );
      await settle();
      expect(cubit.state, isA<NavigatingPaneState>());

      cubit.pressPaneKey('d');
      verify(() => harness.commands.runPaneAction(action)).called(1);

      cubit.pressPaneKey('/');
      expect(cubit.state, isA<FilteringPaneState>());

      harness.publish(browsing([simpleCommand('models.installed')]));
      await settle();
      var closeRequests = 0;
      cubit
        ..onCloseRequested = () {
          closeRequests++;
        }
        ..requestClose();
      expect(closeRequests, 1);
      await cubit.close();
      await harness.close();
    });

    test('emits one update per followed snapshot', () async {
      final harness = SessionHarness();
      final cubit = PaletteCubit(commands: harness.commands);
      final emitted = <PaletteState>[];
      final sub = cubit.stream.listen(emitted.add);
      final command = simpleCommand('a.one');
      harness.publish(browsing([command]));
      await settle();
      harness.publish(browsing([command], error: 'nope'));
      await settle();
      expect(emitted, hasLength(2));
      await sub.cancel();
      await cubit.close();
      await harness.close();
    });
  });
}
