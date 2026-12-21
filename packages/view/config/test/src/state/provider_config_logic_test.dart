import 'dart:async';

import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:fireworks_use_case/fireworks_use_case.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openrouter_use_case/openrouter_use_case.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:test/test.dart';

import '../config_stub.dart';

ProviderConfigEntry _entry(
  String id,
  ProviderEditorKind kind, {
  String? name,
  bool configured = true,
}) => ProviderConfigEntry(
  id: id,
  displayName: name ?? id,
  kind: kind,
  availability: configured
      ? const ProviderReady()
      : const ProviderNotSetUp(ProviderRejected('missing')),
  baseUrl: kind == ProviderEditorKind.genericEndpoint
      ? Uri.parse('https://$id.test/v1')
      : null,
);

final class _Harness {
  _Harness({List<ProviderConfigEntry> entries = const []}) {
    snapshot = ProviderConfigSnapshot(entries);
    when(() => providers.providerConfig).thenAnswer((_) => snapshot);
    when(
      () => providers.providerConfigStream,
    ).thenAnswer((_) => snapshots.stream);
    when(() => config.changes).thenAnswer((_) => const Stream.empty());
    logic = ProviderConfigLogic(
      providers: providers,
      config: config,
      openRouter: OpenRouterConfigKeys.defaults(),
      fireworks: FireworksConfigKeys.defaults(),
    );
    binding = logic.bind()
      ..onOutput<ProviderConfigOutput>(outputs.add)
      ..onOutput<ProviderCommandRequested>(
        (input) => commandRequests.add(input.request),
      );
    addTearDown(() async {
      binding.dispose();
      logic.stop();
      await snapshots.close();
    });
    logic.start();
  }

  final providers = MockProviderUseCase();
  final config = MockConfigUseCase();
  final snapshots = StreamController<ProviderConfigSnapshot>.broadcast();
  final outputs = <ProviderConfigOutput>[];
  final commandRequests = <CommandOpenRequest>[];
  late ProviderConfigSnapshot snapshot;
  late final ProviderConfigLogic logic;
  late final LogicBlockBinding<ProviderConfigState> binding;

  ProviderConfigData get data => logic.value.data;

  void emit(List<ProviderConfigEntry> entries) {
    snapshot = ProviderConfigSnapshot(entries);
    snapshots.add(snapshot);
  }
}

void main() {
  setUpAll(() {
    registerConfigFallbacks();
    registerFallbackValue(OpenAiEndpointPreset.custom);
    registerFallbackValue(const OpenAiEndpointDraft());
  });

  test('starts with the current roster without writing', () {
    final harness = _Harness(
      entries: [_entry('openrouter', ProviderEditorKind.openRouter)],
    );

    expect(harness.logic.value, isA<ProviderRosterState>());
    expect(harness.data.entries.single.id, 'openrouter');
    verifyNever(
      () => harness.providers.saveEndpoint(
        preset: any(named: 'preset'),
        draft: any(named: 'draft'),
        id: any(named: 'id'),
      ),
    );
  });

  test('every preset opens an unsaved draft at its first field to enter', () {
    for (var index = 0; index < openAiEndpointPresets.length; index++) {
      final harness = _Harness();
      final preset = openAiEndpointPresets[index];

      harness.logic.input(const ProviderActivate());
      expect(harness.logic.value, isA<EndpointPresetState>());
      harness.logic
        ..input(ProviderMoveSelection(index))
        ..input(const ProviderActivate());

      expect(harness.logic.value, isA<ProviderDetailsState>());
      expect(harness.data.preset, preset);
      expect(harness.data.draft, preset.draft);
      expect(harness.data.selectedIndex, preset.baseUrl == null ? 0 : 1);
      expect(harness.data.adding, isTrue);
      verifyNever(
        () => harness.providers.saveEndpoint(
          preset: any(named: 'preset'),
          draft: any(named: 'draft'),
        ),
      );
    }
  });

  test('unchanged draft backs out without a confirmation or write', () {
    final harness = _Harness()
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate());

    expect(harness.logic.value, isA<ProviderDetailsState>());
    harness.logic.input(const ProviderBack());

    expect(harness.logic.value, isA<ProviderRosterState>());
    expect(harness.data.draft, isNull);
  });

  test('dirty Back offers choices and discard restores the roster', () {
    final harness = _Harness()
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderConfirmEdit('https://new.test/v1'))
      ..logic.input(const ProviderBack());

    expect(harness.logic.value, isA<DiscardChangesState>());
    harness.logic
      ..input(const ProviderMoveSelection(1))
      ..input(const ProviderActivate());

    expect(harness.logic.value, isA<ProviderRosterState>());
    verifyNever(
      () => harness.providers.saveEndpoint(
        preset: any(named: 'preset'),
        draft: any(named: 'draft'),
      ),
    );
  });

  test('overlay discard abandons only the endpoint draft and closes', () {
    final harness = _Harness()
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderConfirmEdit('https://new.test/v1'))
      ..logic.input(
        const ProviderLeave(ProviderOverlayDestination()),
      );

    expect(harness.logic.value, isA<DiscardChangesState>());
    harness.logic
      ..input(const ProviderMoveSelection(1))
      ..input(const ProviderActivate());

    expect(
      harness.data.dirty,
      isFalse,
    );
    verifyNever(harness.config.cancelSession);
    expect(
      harness.outputs.whereType<ProviderExitCompleted>().single.destination,
      isA<ProviderOverlayDestination>(),
    );
    expect(
      harness.outputs.whereType<ProviderExitCompleted>(),
      hasLength(1),
    );
  });

  test(
    'text validation rejects a bad URL and cancel keeps the working draft',
    () {
      final harness = _Harness()
        ..logic.input(const ProviderActivate())
        ..logic.input(const ProviderActivate());

      harness.logic
        ..input(const ProviderActivate())
        ..input(const ProviderConfirmEdit('/relative'));
      expect(harness.logic.value, isA<EndpointTextEditingState>());
      expect(harness.data.editError, contains('absolute URL'));

      harness.logic.input(const ProviderCancelEdit());
      expect(harness.logic.value, isA<ProviderDetailsState>());
      expect(harness.data.draft!.baseUrl, isEmpty);
    },
  );

  test('save returns a typed validation error and success goes to roster', () {
    final harness = _Harness()
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate());
    when(
      () => harness.providers.saveEndpoint(
        preset: OpenAiEndpointPreset.custom,
        draft: const OpenAiEndpointDraft(),
      ),
    ).thenReturn(const EndpointSaveRejected('Endpoint URL is required.'));
    harness.logic
      ..input(const ProviderMoveSelection(2))
      ..input(const ProviderActivate());
    expect(harness.data.actionError, 'Endpoint URL is required.');
    expect(harness.logic.value, isA<ProviderDetailsState>());

    when(
      () => harness.providers.saveEndpoint(
        preset: OpenAiEndpointPreset.custom,
        draft: const OpenAiEndpointDraft(baseUrl: 'https://a.test/v1'),
      ),
    ).thenReturn(const EndpointSaved('a'));
    harness.logic
      ..input(const ProviderMoveSelection(-2))
      ..input(const ProviderActivate())
      ..input(const ProviderConfirmEdit('https://a.test/v1'))
      ..input(const ProviderMoveSelection(2))
      ..input(const ProviderActivate());

    expect(harness.logic.value, isA<ProviderRosterState>());
    expect(harness.data.selectedId, isNull);
    expect(harness.outputs, contains(isA<ProviderExitCompleted>()));
  });

  test('generic details edit existing values and save preserves identity', () {
    const draft = OpenAiEndpointDraft(
      baseUrl: 'https://alpha.test/v1',
      apiKey: 'secret',
    );
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.endpointDraft('alpha')).thenReturn(draft);
    harness.logic.input(const ProviderActivate());
    expect(harness.logic.value, isA<ProviderDetailsState>());
    expect(harness.data.draft, draft);
    expect(harness.data.dirty, isFalse);

    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderConfirmEdit('https://changed.test/v1'));
    expect(harness.logic.value, isA<ProviderDetailsState>());
    expect(harness.data.dirty, isTrue);
    when(
      () => harness.providers.saveEndpoint(
        preset: OpenAiEndpointPreset.custom,
        draft: const OpenAiEndpointDraft(
          baseUrl: 'https://changed.test/v1',
          apiKey: 'secret',
        ),
        id: 'alpha',
      ),
    ).thenReturn(const EndpointSaved('alpha'));
    harness.logic
      ..input(const ProviderMoveSelection(2))
      ..input(const ProviderActivate());

    expect(harness.logic.value, isA<ProviderRosterState>());
  });

  test('delete asks first and confirms through the use case', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.endpointDraft('alpha')).thenReturn(
      const OpenAiEndpointDraft(baseUrl: 'https://alpha.test/v1'),
    );
    when(() => harness.providers.deleteEndpoint('alpha')).thenReturn(
      const EndpointDeleted(selectedModelWasRemoved: false),
    );
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderMoveSelection(3))
      ..input(const ProviderActivate());
    expect(harness.logic.value, isA<DeleteEndpointState>());

    harness.logic.input(const ProviderBack());
    expect(harness.logic.value, isA<ProviderDetailsState>());
    harness.logic
      ..input(const ProviderMoveSelection(3))
      ..input(const ProviderActivate())
      ..input(const ProviderActivate());
    expect(harness.logic.value, isA<ProviderRosterState>());
    verify(() => harness.providers.deleteEndpoint('alpha')).called(1);
  });

  test('failed deletion keeps the selected draft and can be retried', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.endpointDraft('alpha')).thenReturn(
      const OpenAiEndpointDraft(baseUrl: 'https://alpha.test/v1'),
    );
    when(
      () => harness.providers.deleteEndpoint('alpha'),
    ).thenReturn(const EndpointDeleteFailed('Write failed'));
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderMoveSelection(3))
      ..input(const ProviderActivate())
      ..input(const ProviderActivate());
    expect(harness.data.actionError, 'Write failed');
    expect(harness.data.selectedId, 'alpha');
    when(
      () => harness.providers.deleteEndpoint('alpha'),
    ).thenReturn(const EndpointDeleted(selectedModelWasRemoved: false));
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderActivate());
    expect(harness.logic.value, isA<ProviderRosterState>());
  });

  test('external deletion leaves text editing and returns to roster', () async {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.endpointDraft('alpha')).thenReturn(
      const OpenAiEndpointDraft(baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderActivate());
    expect(harness.logic.value, isA<EndpointTextEditingState>());

    harness.emit(const []);
    await Future<void>.delayed(Duration.zero);

    expect(harness.logic.value, isA<ProviderRosterState>());
    expect(harness.data.draft, isNull);
  });

  test(
    'fixed provider opens only its API key and requests its model picker',
    () {
      final harness = _Harness(
        entries: [_entry('openrouter', ProviderEditorKind.openRouter)],
      );
      harness.logic.input(const ProviderActivate());
      expect(harness.logic.value, isA<ProviderDetailsState>());
      expect(harness.data.draft, isNull);
      expect(
        harness.logic.value.fixedAddress?.key.id,
        'provider.openrouter.api_key',
      );

      harness.logic
        ..input(const ProviderMoveSelection(1))
        ..input(const ProviderActivate());
      expect(
        (harness.commandRequests.single.launchContext
                as ModelPickerLaunchContext?)
            ?.providerId,
        'openrouter',
      );
    },
  );

  test('external command rejection updates the provider error', () {
    final harness = _Harness(
      entries: [_entry('openrouter', ProviderEditorKind.openRouter)],
    )..logic.input(const ProviderActivate());

    harness.logic.input(const ProviderCommandRejected('turn in progress'));

    expect(harness.logic.value, isA<ProviderDetailsState>());
    expect(harness.data.actionError, 'turn in progress');
    expect(harness.outputs, contains(isA<ProviderConfigUpdated>()));
  });

  test('generic details open their provider picker even when keyless', () {
    final harness = _Harness(
      entries: [
        _entry(
          'alpha',
          ProviderEditorKind.genericEndpoint,
          configured: false,
        ),
      ],
    );
    when(() => harness.providers.endpointDraft('alpha')).thenReturn(
      const OpenAiEndpointDraft(baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderMoveSelection(2))
      ..input(const ProviderActivate());

    final request = harness.commandRequests.single;
    expect(
      (request.launchContext as ModelPickerLaunchContext?)?.providerId,
      'alpha',
    );
  });

  test('local opens its command without an endpoint editor', () {
    final harness = _Harness(
      entries: [_entry('local', ProviderEditorKind.local)],
    );
    harness.logic.input(const ProviderActivate());

    expect(harness.commandRequests.single.commandId, 'models.installed');
    expect(harness.logic.value, isA<ProviderRosterState>());
  });

  test('API-key editing tracks config editing until it exits', () {
    final harness = _Harness(
      entries: [_entry('openrouter', ProviderEditorKind.openRouter)],
    );
    final address = OpenRouterConfigKeys.defaults().apiKey.global;
    when(() => harness.config.resolveBase(any())).thenReturn('old-key');
    when(() => harness.config.applyText(address, 'new-key')).thenReturn(
      const ConfigTextApplied(),
    );
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderActivate());

    expect(harness.logic.value, isA<ProviderApiKeyEditingState>());
    expect(
      harness.outputs.whereType<ProviderEditStarted>().single.text,
      'old-key',
    );
    verify(() => harness.config.beginEditing(address)).called(1);
    harness.logic.input(const ProviderConfirmEdit('new-key'));

    expect(harness.logic.value, isA<ProviderDetailsState>());
    expect(harness.data.editingAddress, isNull);
    verify(harness.config.endEditing).called(1);
  });

  test('failed endpoint validation does not restart text editing', () {
    final harness = _Harness()
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate());
    harness.logic
      ..input(const ProviderConfirmEdit('/relative'))
      ..input(const ProviderConfirmEdit('https:///missing'));

    expect(harness.logic.value, isA<EndpointTextEditingState>());
    expect(harness.outputs.whereType<ProviderEditStarted>(), hasLength(1));
  });

  test('leaving a text field resumes the requested page exit', () {
    final harness = _Harness()
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate())
      ..logic.input(const ProviderActivate());
    harness.logic.input(const ProviderLeave(ProviderPageDestination(-2)));

    expect(harness.logic.value.editing, isFalse);
    expect(
      (harness.outputs.whereType<ProviderExitCompleted>().single.destination
              as ProviderPageDestination)
          .delta,
      -2,
    );
  });

  test('canceling delete restores its action in a dirty endpoint', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.endpointDraft('alpha')).thenReturn(
      const OpenAiEndpointDraft(baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderActivate())
      ..input(const ProviderConfirmEdit('https://changed.test/v1'))
      ..input(const ProviderMoveSelection(4))
      ..input(const ProviderActivate());

    expect(harness.logic.value, isA<DeleteEndpointState>());
    harness.logic.input(const ProviderBack());

    expect(harness.logic.value, isA<ProviderDetailsState>());
    expect(
      harness.data.endpointActions[harness.data.selectedIndex],
      ProviderEndpointAction.delete,
    );
  });

  test('delete warning follows the selected provider snapshot', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.endpointDraft('alpha')).thenReturn(
      const OpenAiEndpointDraft(baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const ProviderActivate())
      ..input(const ProviderMoveSelection(3))
      ..input(const ProviderActivate());
    final state = harness.logic.value as DeleteEndpointState;
    expect(state.deletesSelectedModel, isFalse);

    harness.logic.input(
      ProviderSnapshotChanged(
        ProviderConfigSnapshot(
          harness.data.entries,
          selectedProviderId: 'alpha',
        ),
      ),
    );

    expect(state.deletesSelectedModel, isTrue);
    verifyNever(() => harness.providers.settings);
  });
}
