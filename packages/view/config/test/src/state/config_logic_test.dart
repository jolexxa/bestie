import 'dart:async';

import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../config_stub.dart';

final _temperature = ConfigKey<double>(
  id: 'provider.sampling.temperature',
  path: const ['provider', 'sampling', 'temperature'],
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

final _info = ConfigInfoPage(
  id: 'info',
  label: 'Info',
  rowCount: (entryCount) => entryCount,
  visualIndex: (rowIndex, entryCount) => rowIndex,
);

ConfigLayout _layout({String initialPageId = 'model'}) => ConfigLayout(
  initialPageId: initialPageId,
  pages: [
    ConfigParamPage(
      id: 'model',
      label: 'Model',
      sections: [
        ConfigSection(heading: 'Sampling', addresses: [_temperature.global]),
      ],
    ),
    _info,
  ],
);

void main() {
  setUpAll(registerConfigFallbacks);

  late MockConfigUseCase useCase;
  late StreamController<ConfigChange> changes;
  late List<ConfigOutput> outputs;

  ConfigLogic start({String initialPageId = 'model'}) {
    final logic = ConfigLogic(
      configUseCase: useCase,
      availableTools: toolUpdates(),
      layout: _layout(initialPageId: initialPageId),
      editors: const {},
    );
    final binding = logic.bind()
      ..onOutput<ConfigStateUpdated>(outputs.add)
      ..onOutput<ConfigEditStarted>(outputs.add)
      ..onOutput<CloseRequested>(outputs.add)
      ..onOutput<PageChanged>(outputs.add);
    addTearDown(() {
      binding.dispose();
      logic.stop();
    });
    logic.start();
    return logic;
  }

  setUp(() {
    useCase = MockConfigUseCase();
    changes = StreamController<ConfigChange>.broadcast();
    when(() => useCase.changes).thenAnswer((_) => changes.stream);
    when(() => useCase.readMap(any())).thenReturn(const {});
    when(() => useCase.resolveBase(any())).thenReturn(0.3);
    outputs = [];
  });

  tearDown(() => changes.close());

  test('back at the collection root requests closing settings', () {
    start().input(const CollectionBack());
    expect(outputs.whereType<CloseRequested>(), hasLength(1));
  });

  test('starts editing from the value the setting holds', () {
    final logic = start();
    final state = logic.input(const BeginEdit());

    expect(state, isA<EditingState>());
    expect(outputs.whereType<ConfigEditStarted>().single.text, '0.3');
    verify(() => useCase.beginEditing(_temperature.global)).called(1);
  });

  group('reset', () {
    test('clears a value the user chose', () {
      when(() => useCase.isExplicitBase(any())).thenReturn(true);
      start().input(const ResetParam());

      verify(
        () => useCase.updateBase(
          _temperature.global,
          const ConfigEditBase.clear(),
        ),
      ).called(1);
      expect(outputs, [isA<ConfigStateUpdated>()]);
    });

    test('leaves a default alone', () {
      when(() => useCase.isExplicitBase(any())).thenReturn(false);
      start().input(const ResetParam());

      verifyNever(() => useCase.updateBase(any(), any()));
      expect(outputs, isEmpty);
    });
  });

  group('on a page with no settings', () {
    test('adjusting, editing and resetting do nothing', () {
      final logic = start(initialPageId: 'info')
        ..input(const InlineAdjust(1))
        ..input(const ResetParam());
      final state = logic.input(const BeginEdit());

      expect(state, isA<BrowsingState>());
      verifyNever(() => useCase.updateBase(any(), any()));
      verifyNever(() => useCase.beginEditing(any()));
      expect(outputs, isEmpty);
    });

    test('a refresh ends editing when the selection has disappeared', () async {
      final logic = ConfigLogic(
        configUseCase: useCase,
        availableTools: toolUpdates(),
        layout: _layout(initialPageId: 'info'),
        editors: const {},
      );
      logic.restoreState(logic.get<EditingState>());
      addTearDown(logic.stop);
      logic.start();

      final state = logic.input(const ConfirmEdit('1'));

      expect(state, isA<EditingState>());
      verifyNever(() => useCase.applyText(any(), any()));

      changes.add(ConfigChange([_temperature.global]));
      await Future<void>.delayed(Duration.zero);
      expect(logic.value, isA<BrowsingState>());
      expect(logic.value.selectedIndex, 0);
      verify(useCase.endEditing).called(1);
    });
  });

  test('an unknown page has nothing to select', () {
    final logic = start(initialPageId: 'gone');
    final state = logic.input(const MoveSelection(1));

    expect(state.selectedPage, isNull);
    expect(state.selectionMax, -1);
    expect(state.selectedIndex, 0);
    expect(outputs, isEmpty);
  });

  test('redraws when config changes while browsing', () async {
    final logic = start();

    changes.add(ConfigChange([_temperature.global]));
    await Future<void>.delayed(Duration.zero);

    expect(logic.value, isA<BrowsingState>());
    expect(outputs, [isA<ConfigStateUpdated>()]);
  });

  test('redraws when config changes while editing', () async {
    final logic = start()..input(const BeginEdit());
    outputs.clear();

    changes.add(ConfigChange([_temperature.global]));
    await Future<void>.delayed(Duration.zero);

    expect(logic.value, isA<EditingState>());
    expect(outputs, [isA<ConfigStateUpdated>()]);
  });
}
