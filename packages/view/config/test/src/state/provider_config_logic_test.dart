import 'dart:async';

import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:command_protocol/command_protocol.dart';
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
    when(() => providers.roster).thenAnswer((_) => snapshot);
    when(
      () => providers.rosterStream,
    ).thenAnswer((_) => snapshots.stream);
    when(() => config.changes).thenAnswer((_) => const Stream.empty());
    logic = CollectionLogic(
      editor: providers,
      config: config,
      section: accounts,
    );
    binding = logic.bind()
      ..onOutput<ChangePage>((event) => pages.add(event.delta))
      ..onOutput<ConfigOutput>(outputs.add)
      ..onOutput<ConfigCommandRequested>(
        (input) => commandRequests.add(input.request),
      );
    addTearDown(() async {
      binding.dispose();
      logic.stop();
      await snapshots.close();
    });
    logic.start();
  }

  final MockProviderUseCase providers = mockProviders();
  final config = MockConfigUseCase();
  final snapshots = StreamController<ProviderConfigSnapshot>.broadcast(
    sync: true,
  );
  final outputs = <ConfigOutput>[];
  final pages = <int>[];
  final commandRequests = <CommandOpenRequest>[];
  late ProviderConfigSnapshot snapshot;
  late final CollectionLogic logic;
  late final LogicBlockBinding<CollectionState> binding;

  CollectionData get data => logic.value.data;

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

    expect(harness.logic.value, isA<CollectionRosterState>());
    expect(harness.data.roster.entries.single.id, 'openrouter');
    verifyNever(
      () => harness.providers.saveDraft(any()),
    );
  });

  test('every preset opens an unsaved draft at its first field to enter', () {
    for (var index = 0; index < openAiEndpointPresets.length; index++) {
      final harness = _Harness();
      final preset = openAiEndpointPresets[index];

      harness.logic.input(const CollectionActivate());
      expect(harness.logic.value, isA<CollectionPresetState>());
      harness.logic
        ..input(MoveSelection(index))
        ..input(const CollectionActivate());

      expect(harness.logic.value, isA<CollectionDetailsState>());
      expect(harness.data.preset?.id, preset.id);
      expect(
        harness.data.draft?.read(providerKeys.endpoints.baseUrl),
        preset.draft.baseUrl,
      );
      expect(harness.data.selectedIndex, preset.baseUrl == null ? 0 : 1);
      expect(harness.data.draft?.id, isNull);
      verifyNever(
        () => harness.providers.saveDraft(any()),
      );
    }
  });

  test('unchanged draft backs out without a confirmation or write', () {
    final harness = _Harness()
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate());

    expect(harness.logic.value, isA<CollectionDetailsState>());
    harness.logic.input(const RequestClose());

    expect(harness.logic.value, isA<CollectionRosterState>());
    expect(harness.data.draft, isNull);
  });

  test('dirty Back offers choices and discard restores the roster', () {
    final harness = _Harness()
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate())
      ..logic.input(const ConfirmEdit('https://new.test/v1'))
      ..logic.input(const RequestClose());

    expect(harness.logic.value, isA<CollectionDiscardState>());
    harness.logic
      ..input(const MoveSelection(1))
      ..input(const CollectionActivate());

    expect(harness.logic.value, isA<CollectionRosterState>());
    verifyNever(
      () => harness.providers.saveDraft(any()),
    );
  });

  test('page discard abandons only the endpoint draft', () {
    final harness = _Harness()
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate())
      ..logic.input(const ConfirmEdit('https://new.test/v1'))
      ..logic.input(
        const ChangePage(1),
      );

    expect(harness.logic.value, isA<CollectionDiscardState>());
    harness.logic
      ..input(const MoveSelection(1))
      ..input(const CollectionActivate());

    expect(
      harness.data.dirty,
      isFalse,
    );
    verifyNever(harness.config.cancelSession);
    expect(harness.pages, [1]);
  });

  test(
    'text validation rejects a bad URL and cancel keeps the working draft',
    () {
      final harness = _Harness()
        ..logic.input(const CollectionActivate())
        ..logic.input(const CollectionActivate());

      harness.logic
        ..input(const CollectionActivate())
        ..input(const ConfirmEdit('/relative'));
      expect(harness.logic.value, isA<CollectionEditingState>());
      expect(harness.data.editError, contains('absolute URL'));

      harness.logic.input(const CancelEdit());
      expect(harness.logic.value, isA<CollectionDetailsState>());
      expect(harness.data.draft!.read(providerKeys.endpoints.baseUrl), isEmpty);
    },
  );

  test('save returns a typed validation error and success goes to roster', () {
    final harness = _Harness()
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate());
    when(
      () => harness.providers.saveDraft(any()),
    ).thenReturn(const ConfigEntryInvalid('Endpoint URL is required.'));
    harness.logic
      ..input(const MoveSelection(2))
      ..input(const CollectionActivate());
    expect(harness.data.actionError, 'Endpoint URL is required.');
    expect(harness.logic.value, isA<CollectionDetailsState>());

    when(
      () => harness.providers.saveDraft(any()),
    ).thenReturn(const ConfigEntrySaved('a'));
    harness.logic
      ..input(const MoveSelection(-2))
      ..input(const CollectionActivate())
      ..input(const ConfirmEdit('https://a.test/v1'))
      ..input(const MoveSelection(2))
      ..input(const CollectionActivate());

    expect(harness.logic.value, isA<CollectionRosterState>());
    expect(harness.data.selectedId, isNull);
    expect(harness.data.draft, isNull);
  });

  test('generic details edit existing values and save preserves identity', () {
    final draft = endpointDraft(
      id: 'alpha',
      baseUrl: 'https://alpha.test/v1',
      apiKey: 'secret',
    );
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.loadDraft('alpha')).thenReturn(draft);
    harness.logic.input(const CollectionActivate());
    expect(harness.logic.value, isA<CollectionDetailsState>());
    expect(harness.data.draft, draft);
    expect(harness.data.dirty, isFalse);

    harness.logic
      ..input(const CollectionActivate())
      ..input(const ConfirmEdit('https://changed.test/v1'));
    expect(harness.logic.value, isA<CollectionDetailsState>());
    expect(harness.data.dirty, isTrue);
    when(
      () => harness.providers.saveDraft(any()),
    ).thenReturn(const ConfigEntrySaved('alpha'));
    harness.logic
      ..input(const MoveSelection(2))
      ..input(const CollectionActivate());

    expect(harness.logic.value, isA<CollectionRosterState>());
    final saved =
        verify(() => harness.providers.saveDraft(captureAny())).captured.single
            as ConfigEntryDraft;
    expect(saved.id, 'alpha');
    expect(
      saved.read(providerKeys.endpoints.baseUrl),
      'https://changed.test/v1',
    );
    expect(saved.read(providerKeys.endpoints.apiKey), 'secret');
  });

  test('delete asks first and confirms through the use case', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.loadDraft('alpha')).thenReturn(
      endpointDraft(id: 'alpha', baseUrl: 'https://alpha.test/v1'),
    );
    when(() => harness.providers.deleteEntry('alpha')).thenReturn(
      const ConfigEntryDeleted(),
    );
    harness.logic
      ..input(const CollectionActivate())
      ..input(const MoveSelection(3))
      ..input(const CollectionActivate());
    expect(harness.logic.value, isA<CollectionDeleteState>());

    harness.logic.input(const RequestClose());
    expect(harness.logic.value, isA<CollectionDetailsState>());
    harness.logic
      ..input(const MoveSelection(3))
      ..input(const CollectionActivate())
      ..input(const CollectionActivate());
    expect(harness.logic.value, isA<CollectionRosterState>());
    verify(() => harness.providers.deleteEntry('alpha')).called(1);
  });

  test('failed deletion keeps the selected draft and can be retried', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.loadDraft('alpha')).thenReturn(
      endpointDraft(id: 'alpha', baseUrl: 'https://alpha.test/v1'),
    );
    when(
      () => harness.providers.deleteEntry('alpha'),
    ).thenReturn(const ConfigEntryWriteFailed('Write failed'));
    harness.logic
      ..input(const CollectionActivate())
      ..input(const MoveSelection(3))
      ..input(const CollectionActivate())
      ..input(const CollectionActivate());
    expect(harness.data.actionError, 'Write failed');
    expect(harness.data.selectedId, 'alpha');
    when(
      () => harness.providers.deleteEntry('alpha'),
    ).thenReturn(const ConfigEntryDeleted());
    harness.logic
      ..input(const CollectionActivate())
      ..input(const CollectionActivate());
    expect(harness.logic.value, isA<CollectionRosterState>());
  });

  test('external deletion leaves text editing and returns to roster', () async {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.loadDraft('alpha')).thenReturn(
      endpointDraft(id: 'alpha', baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const CollectionActivate())
      ..input(const CollectionActivate());
    expect(harness.logic.value, isA<CollectionEditingState>());

    harness.emit(const []);
    await Future<void>.delayed(Duration.zero);

    expect(harness.logic.value, isA<CollectionRosterState>());
    expect(harness.data.draft, isNull);
  });

  test(
    'fixed provider opens only its API key and requests its model picker',
    () {
      final harness = _Harness(
        entries: [_entry('openrouter', ProviderEditorKind.openRouter)],
      );
      harness.logic.input(const CollectionActivate());
      expect(harness.logic.value, isA<CollectionDetailsState>());
      expect(harness.data.draft, isNull);
      expect(
        (harness.logic.value.selected as CollectionField).key.id,
        'provider.openrouter.api_key',
      );

      harness.logic
        ..input(const MoveSelection(1))
        ..input(const CollectionActivate());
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
    )..logic.input(const CollectionActivate());

    harness.logic.input(const CollectionCommandRejected('turn in progress'));

    expect(harness.logic.value, isA<CollectionDetailsState>());
    expect(harness.data.actionError, 'turn in progress');
    expect(harness.outputs, contains(isA<ConfigStateUpdated>()));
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
    when(() => harness.providers.loadDraft('alpha')).thenReturn(
      endpointDraft(id: 'alpha', baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const CollectionActivate())
      ..input(const MoveSelection(2))
      ..input(const CollectionActivate());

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
    harness.logic.input(const CollectionActivate());

    expect(harness.commandRequests.single.commandId, 'models.installed');
    expect(harness.logic.value, isA<CollectionRosterState>());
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
      ..input(const CollectionActivate())
      ..input(const CollectionActivate());

    expect(harness.logic.value, isA<CollectionEditingState>());
    expect(
      harness.outputs.whereType<ConfigEditStarted>().single.text,
      'old-key',
    );
    verify(() => harness.config.beginEditing(address)).called(1);
    when(() => harness.config.applyText(address, 'bad')).thenReturn(
      const ConfigTextRejected('Invalid key'),
    );
    harness.logic.input(const ConfirmEdit('bad'));
    expect(harness.logic.value, isA<CollectionEditingState>());
    expect(harness.data.editError, 'Invalid key');
    harness.logic.input(const ConfirmEdit('new-key'));

    expect(harness.logic.value, isA<CollectionDetailsState>());
    expect(harness.logic.value.editing, isFalse);
    verify(harness.config.endEditing).called(1);
  });

  test('failed endpoint validation does not restart text editing', () {
    final harness = _Harness()
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate());
    harness.logic
      ..input(const ConfirmEdit('/relative'))
      ..input(const ConfirmEdit('https:///missing'));

    expect(harness.logic.value, isA<CollectionEditingState>());
    expect(harness.outputs.whereType<ConfigEditStarted>(), hasLength(1));
  });

  test('leaving a text field resumes the requested page exit', () {
    final harness = _Harness()
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate())
      ..logic.input(const CollectionActivate());
    harness.logic.input(const ChangePage(-2));

    expect(harness.logic.value.editing, isFalse);
    expect(harness.pages, [-2]);
  });

  test('canceling delete restores its action in a dirty endpoint', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.loadDraft('alpha')).thenReturn(
      endpointDraft(id: 'alpha', baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const CollectionActivate())
      ..input(const CollectionActivate())
      ..input(const ConfirmEdit('https://changed.test/v1'))
      ..input(const MoveSelection(4))
      ..input(const CollectionActivate());

    expect(harness.logic.value, isA<CollectionDeleteState>());
    harness.logic.input(const RequestClose());

    expect(harness.logic.value, isA<CollectionDetailsState>());
    expect(
      harness.logic.value.selected.action,
      CollectionAction.delete,
    );
  });

  test('delete warning follows the selected provider snapshot', () {
    final harness = _Harness(
      entries: [_entry('alpha', ProviderEditorKind.genericEndpoint)],
    );
    when(() => harness.providers.loadDraft('alpha')).thenReturn(
      endpointDraft(id: 'alpha', baseUrl: 'https://alpha.test/v1'),
    );
    harness.logic
      ..input(const CollectionActivate())
      ..input(const MoveSelection(3))
      ..input(const CollectionActivate());
    final state = harness.logic.value as CollectionDeleteState;
    expect(state.selected.description, contains('Enter confirms'));
    harness.snapshots.add(
      ProviderConfigSnapshot(
        harness.snapshot.entries,
        selectedProviderId: 'alpha',
      ),
    );
    expect(state.selected.description, contains('Chat will stop'));
    verifyNever(() => harness.providers.settings);
  });
}
