import 'dart:async';

import 'package:agents_use_case/agents_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:blocterm/blocterm.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import '../config_stub.dart';

class _Agents extends Mock implements AgentsUseCase {}

final ConfigKey<double> _temperature = ConfigKey<double>(
  id: 'temperature',
  path: const ['temperature'],
  codec: ConfigCodecs.doubles,
  defaultValue: () => 0.7,
  field: const NumericField<double>(
    label: 'Temperature',
    description: 'randomness',
    min: 0,
    max: 2,
    step: 0.1,
  ),
);

void main() {
  setUpAll(registerConfigFallbacks);

  late MockConfigUseCase useCase;
  late _Agents agents;
  late StreamController<ConfigChange> changes;
  late StreamController<AppOverlay> overlays;
  late ConfigCubit cubit;
  late int closes;

  setUp(() {
    useCase = MockConfigUseCase();
    agents = _Agents();
    final tools = toolUpdates();
    when(() => agents.availableTools).thenAnswer((_) => tools.stream);
    changes = StreamController<ConfigChange>.broadcast();
    overlays = StreamController<AppOverlay>.broadcast();
    when(() => useCase.changes).thenAnswer((_) => changes.stream);
    when(() => useCase.readMap(any())).thenReturn(const {});
    when(() => useCase.resolveBase(any())).thenReturn(0.7);
    closes = 0;
  });

  tearDown(() async {
    await overlays.close();
    await changes.close();
  });

  Component host() => MultiRepositoryProvider(
    providers: [
      RepositoryProvider<ConfigUseCase>.value(value: useCase),
      RepositoryProvider<ConfigLayout>.value(
        value: ConfigLayout(
          initialPageId: 'model',
          pages: [
            ConfigParamPage(
              id: 'model',
              label: 'Model',
              sections: [
                ConfigSection(
                  heading: 'Model',
                  addresses: [_temperature.global],
                ),
              ],
            ),
          ],
        ),
      ),
      const RepositoryProvider<Map<String, ConfigCollectionEditor>>.value(
        value: {},
      ),
      RepositoryProvider<AgentsUseCase>.value(value: agents),
    ],
    child: ConfigComponent(
      overlayChanges: overlays.stream,
      onCloseRequested: () => closes++,
      onSaveFailed: () => overlays.add(AppOverlay.config),
      onCommandRequested: (_) => const CommandOpened(),
      child: Builder(
        builder: (context) {
          cubit = BlocProvider.of<ConfigCubit>(context);
          return const SizedBox();
        },
      ),
    ),
  );

  Future<void> show(NoctermTester tester, AppOverlay overlay) async {
    overlays.add(overlay);
    await Future<void>.delayed(Duration.zero);
    await tester.pump();
  }

  test('provides a cubit that asks the host to close', () async {
    await testNocterm('config component close', (tester) async {
      await tester.pumpComponent(host());

      cubit.requestClose();
      expect(closes, 1);
    });
  });

  test('opens a session when the config overlay comes up, once', () async {
    await testNocterm('config component open', (tester) async {
      await tester.pumpComponent(host());

      await show(tester, AppOverlay.none);
      verifyNever(useCase.beginSession);
      await show(tester, AppOverlay.config);
      await show(tester, AppOverlay.config);
      verify(useCase.beginSession).called(1);
    });
  });

  test('closes the session and drops any edit when it goes away', () async {
    await testNocterm('config component hide', (tester) async {
      await tester.pumpComponent(host());
      await show(tester, AppOverlay.config);
      cubit.beginEdit();
      expect(cubit.state.editing, isTrue);

      await show(tester, AppOverlay.palette);
      expect(cubit.state.editing, isFalse);
      verify(useCase.endEditing).called(1);
      verify(useCase.endSession).called(1);
    });
  });

  test('a failed save reopens the settings session for retry', () async {
    await testNocterm('config retry', (tester) async {
      when(useCase.endSession).thenReturn(ConfigCommitFailed.write);
      await tester.pumpComponent(host());
      await show(tester, AppOverlay.config);
      await show(tester, AppOverlay.none);
      expect(cubit.state.data.saveError, ConfigCommitFailed.write.message);
      verify(useCase.beginSession).called(2);
      when(useCase.endSession).thenReturn(const ConfigCommitted());
      await show(tester, AppOverlay.none);
      expect(cubit.state.data.saveError, isNull);
    });
  });

  test('stops listening once it leaves the screen', () async {
    await testNocterm('config component dispose', (tester) async {
      await tester.pumpComponent(host());
      await tester.pumpComponent(const SizedBox());

      await show(tester, AppOverlay.config);
      verifyNever(useCase.beginSession);
    });
  });
}
