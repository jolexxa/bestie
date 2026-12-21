import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_repository/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:test/test.dart';
import 'package:ui_state_repository/ui_state_repository.dart';

final class _MockProviders extends Mock implements ProviderRepository {}

final class _MockAgents extends Mock implements AgentRepository {}

final class _MockSession extends Mock implements AgentSession {}

final class _MockUiState extends Mock implements UiStateRepository {}

final class _Harness {
  _Harness({List<ProviderRosterEntry>? roster, FakeConfigRepository? store})
    : config = store ?? FakeConfigRepository(),
      roster = roster ?? const [] {
    when(() => providers.roster).thenReturn(this.roster);
    when(
      () => providers.rosterStream,
    ).thenAnswer((_) => rosterChanges.stream);
    when(() => providers.status).thenReturn(
      const ProviderStatusUnconfigured(),
    );
    when(
      () => providers.statusStream,
    ).thenAnswer((_) => const Stream<ProviderStatus>.empty());
    when(() => agents.primary).thenReturn(session);
    when(() => agents.subagentsStream).thenAnswer((_) => const Stream.empty());
    when(() => agents.canSwitchModels).thenAnswer((_) => true);
    when(() => session.conversationPhase).thenReturn(ConversationPhase.idle);
    when(
      () => agents.primaryConversationStream,
    ).thenAnswer((_) => const Stream<ConversationState>.empty());
    when(
      () => agents.spendStream,
    ).thenAnswer((_) => const Stream<double>.empty());
    when(() => uiState.current).thenReturn(const UiState());
    useCase = ProviderUseCase(
      config: config,
      configKeys: keys,
      providerRepository: providers,
      agentRepository: agents,
      uiState: uiState,
    );
    addTearDown(useCase.dispose);
    addTearDown(rosterChanges.close);
  }

  final FakeConfigRepository config;
  final keys = ProviderConfigKeys.defaults();
  final providers = _MockProviders();
  final agents = _MockAgents();
  final session = _MockSession();
  final uiState = _MockUiState();
  final rosterChanges = StreamController<List<ProviderRosterEntry>>.broadcast();
  final List<ProviderRosterEntry> roster;
  late final ProviderUseCase useCase;

  ConfigMap get entries => config.readMap(keys.endpoints.collection);

  void seed(String id, ConfigMap value) => config.seed({
    keys.endpoints.collection.entry(id): value,
  });
}

ProviderRosterEntry _provider(
  String id, {
  String? name,
  ProviderAvailability availability = const ProviderReady(),
}) => ProviderRosterEntry(
  id: id,
  displayName: name ?? id,
  availability: availability,
);

void main() {
  test('read-only changes preserve the saved endpoint', () {
    final harness = _Harness(
      store: FakeConfigRepository()
        ..commitFailure = ConfigCommitFailed.readOnly,
    )..seed('work', {'baseUrl': 'https://work.test/v1'});
    final editor = harness.useCase;
    final draft = editor.loadDraft('work')!;
    expect(
      editor.saveDraft(draft.withValue(harness.keys.endpoints.apiKey, 'new')),
      isA<ConfigEntryWriteFailed>(),
    );
    expect(editor.deleteEntry('work'), isA<ConfigEntryWriteFailed>());
    expect(editor.loadDraft('work')!.hasSameValues(draft), isTrue);
  });

  test('account presets start on the first field requiring input', () {
    final keys = ProviderConfigKeys.defaults();
    final section = keys.accounts(
      openRouter: keys.endpoints.apiKey.at(
        keys.endpoints.collection.scopeOf('openrouter'),
      ),
      fireworks: keys.endpoints.apiKey.at(
        keys.endpoints.collection.scopeOf('fireworks'),
      ),
    );
    expect(section.fixedFields.keys, containsAll(['openrouter', 'fireworks']));
    for (final preset in openAiEndpointPresets) {
      final row = section.presets.singleWhere((p) => p.id == preset.id);
      expect(
        row.initialField,
        preset.baseUrl == null ? keys.endpoints.baseUrl : keys.endpoints.apiKey,
      );
    }
  });

  test('presets offer two-field drafts and never write by themselves', () {
    final harness = _Harness();

    expect(OpenAiEndpointPreset.neuralWatt.draft.baseUrl, contains('/v1'));
    expect(OpenAiEndpointPreset.custom.draft, const OpenAiEndpointDraft());
    expect(harness.entries, isEmpty);
  });

  for (final preset in openAiEndpointPresets) {
    test('two ${preset.displayName} instances keep independent settings', () {
      final harness = _Harness();
      final draft = preset.draft.copyWith(
        baseUrl: preset.baseUrl ?? 'https://example.test/v1',
      );
      expect(harness.entries, isEmpty);
      final first =
          harness.useCase.saveEndpoint(preset: preset, draft: draft)
              as EndpointSaved;
      final id = harness.entries.keys.single;
      expect(first, EndpointSaved(id));
      harness.useCase.selectModel('$id:team/model');
      final second = harness.useCase.saveEndpoint(
        preset: preset,
        draft: draft.copyWith(apiKey: 'second'),
      );
      expect(second, EndpointSaved('$id-2'));
      harness.useCase.saveEndpoint(
        id: id,
        preset: preset,
        draft: draft.copyWith(baseUrl: 'https://changed.test/v1'),
      );
      final endpoints = harness.keys.readEndpoints(harness.config);
      expect(harness.useCase.endpointDefinitions, endpoints);
      expect(endpoints.map((e) => e.id), [id, '$id-2']);
      expect(endpoints.first.baseUrl, Uri.parse('https://changed.test/v1'));
      expect(endpoints.first.apiKey, isNull);
      expect(endpoints.last.apiKey, 'second');
      expect(endpoints.last.baseUrl, Uri.parse(draft.baseUrl));
      expect(harness.useCase.settings.model?.qualified, '$id:team/model');
    });
  }

  test(
    'collection editing keeps credentials local and allocates IDs on save',
    () {
      final harness = _Harness(
        roster: [_provider('local'), _provider('openrouter')],
      );
      final ConfigCollectionEditor editor = harness.useCase;
      final keys = harness.keys.endpoints;
      expect(editor.collectionId, keys.collection.key.id);
      expect(
        editor.roster.entry('local')?.command?.request.commandId,
        'models.installed',
      );
      expect(editor.roster.entry('openrouter')?.editable, isFalse);
      expect(editor.roster.entries.clear, throwsUnsupportedError);
      final draft = editor.createDraft(presetId: 'hyper');
      expect(draft.id, isNull);
      expect(draft.read(keys.baseUrl), 'https://hyper.charm.land/v1');
      expect(harness.entries, isEmpty);
      final changed = draft.withValue(keys.apiKey, 'secret');
      expect(changed.toString(), isNot(contains('secret')));
      expect(draft.read(keys.apiKey), isEmpty);
      expect((editor.saveDraft(changed) as ConfigEntrySaved).id, 'hyper');
      expect(editor.loadDraft('hyper')?.read(keys.apiKey), 'secret');
      expect(editor.saveDraft(editor.createDraft()), isA<ConfigEntryInvalid>());
      final editing = editor.loadDraft('hyper')!;
      expect(editor.deleteEntry('hyper'), isA<ConfigEntryDeleted>());
      expect(editor.saveDraft(editing), isA<ConfigEntryMissing>());
      expect(editor.deleteEntry('hyper'), isA<ConfigEntryMissing>());
      expect(editor.loadDraft('hyper'), isNull);
    },
  );

  test('drafts redact keys and compare their actual values', () {
    const draft = OpenAiEndpointDraft(baseUrl: 'https://a.test', apiKey: 'x');

    expect(draft.toString(), isNot(contains('apiKey: x')));
    expect(draft.toString(), contains('apiKey: set'));
    expect(draft.copyWith(apiKey: ''), isNot(draft));
    expect(draft.copyWith(), draft);
    expect(draft.hashCode, draft.copyWith().hashCode);
  });

  test('saving requires a nonempty absolute URL with a host', () {
    final harness = _Harness();

    for (final url in ['', '   ', '/relative', 'https:///missing']) {
      final result = harness.useCase.saveEndpoint(
        preset: OpenAiEndpointPreset.custom,
        draft: OpenAiEndpointDraft(baseUrl: url),
      );
      expect(result, isA<EndpointSaveRejected>(), reason: url);
    }
    expect(harness.entries, isEmpty);
  });

  test('saving a no-key custom endpoint trims and derives host identity', () {
    final harness = _Harness();

    final result = harness.useCase.saveEndpoint(
      preset: OpenAiEndpointPreset.custom,
      draft: const OpenAiEndpointDraft(
        baseUrl: '  http://localhost:8080/v1  ',
        apiKey: '   ',
      ),
    );

    expect(result, const EndpointSaved('localhost'));
    expect(harness.entries['localhost'], {
      'displayName': 'localhost',
      'contextWindow': 32768,
      'baseUrl': 'http://localhost:8080/v1',
    });
  });

  test('new IDs avoid saved and live provider IDs and names get suffixes', () {
    final harness =
        _Harness(
          roster: [
            _provider('neuralwatt'),
            _provider('neuralwatt-2'),
          ],
        )..seed('neuralwatt', {
          'displayName': 'NeuralWatt',
          'baseUrl': 'https://api.neuralwatt.com/v1',
        });

    final result = harness.useCase.saveEndpoint(
      preset: OpenAiEndpointPreset.neuralWatt,
      draft: const OpenAiEndpointDraft(
        baseUrl: 'https://api.neuralwatt.com/v1',
        apiKey: ' secret ',
      ),
    );

    expect(result, const EndpointSaved('neuralwatt-3'));
    expect(harness.entries['neuralwatt-3'], {
      'displayName': 'NeuralWatt 2',
      'contextWindow': 32768,
      'baseUrl': 'https://api.neuralwatt.com/v1',
      'apiKey': 'secret',
    });
  });

  test('a third copy of a provider gets a unique label', () {
    final harness = _Harness();
    for (var i = 0; i < 3; i++) {
      harness.useCase.saveEndpoint(
        preset: OpenAiEndpointPreset.neuralWatt,
        draft: OpenAiEndpointPreset.neuralWatt.draft,
      );
    }
    expect(
      harness.entries['neuralwatt-3'],
      containsPair('displayName', 'NeuralWatt 3'),
    );
  });

  test('editing preserves metadata and removes a cleared API key', () {
    final harness = _Harness()
      ..seed('alpha', {
        'displayName': 'Existing name',
        'baseUrl': 'https://old.test/v1',
        'apiKey': 'old',
        'contextWindow': 131072,
        'futureMetadata': true,
      });

    expect(
      harness.useCase.endpointDraft('alpha'),
      const OpenAiEndpointDraft(
        baseUrl: 'https://old.test/v1',
        apiKey: 'old',
      ),
    );
    final result = harness.useCase.saveEndpoint(
      id: 'alpha',
      preset: OpenAiEndpointPreset.custom,
      draft: const OpenAiEndpointDraft(baseUrl: 'https://new.test/v1'),
    );

    expect(result, const EndpointSaved('alpha'));
    expect(harness.entries['alpha'], {
      'displayName': 'Existing name',
      'contextWindow': 131072,
      'futureMetadata': true,
      'baseUrl': 'https://new.test/v1',
    });
  });

  test('missing endpoint reads, saves and deletes are inert typed results', () {
    final harness = _Harness();

    expect(harness.useCase.endpointDraft('missing'), isNull);
    expect(
      harness.useCase.saveEndpoint(
        id: 'missing',
        preset: OpenAiEndpointPreset.custom,
        draft: const OpenAiEndpointDraft(baseUrl: 'https://a.test/v1'),
      ),
      const EndpointSaveMissing(),
    );
    expect(
      harness.useCase.deleteEndpoint('missing'),
      const EndpointDeleteMissing(),
    );
    expect(harness.entries, isEmpty);
  });

  test('delete reports whether the selected model provider was removed', () {
    final harness = _Harness()
      ..seed('alpha', {'baseUrl': 'https://a.test/v1'})
      ..seed('beta', {'baseUrl': 'https://b.test/v1'});
    harness.config[harness.keys.model.id] = 'alpha:model';

    expect(
      harness.useCase.deleteEndpoint('alpha'),
      const EndpointDeleted(selectedModelWasRemoved: true),
    );
    expect(
      harness.useCase.deleteEndpoint('beta'),
      const EndpointDeleted(selectedModelWasRemoved: false),
    );
    expect(harness.entries, isEmpty);
  });

  test(
    'snapshot combines live availability and safe generic metadata',
    () async {
      final harness =
          _Harness(
            roster: [
              _provider('local', name: 'Built-in server'),
              _provider('openrouter', name: 'OpenRouter'),
              _provider(
                'fireworks',
                name: 'Fireworks AI',
                availability: const ProviderNotSetUp(ProviderAuthFailed('key')),
              ),
              _provider('alpha', name: 'Alpha'),
            ],
          )..seed('alpha', {
            'displayName': 'Alpha',
            'baseUrl': 'https://a.test/v1',
            'apiKey': 'do-not-publish',
          });
      final snapshots = <ProviderConfigSnapshot>[];
      final subscription = harness.useCase.providerConfigStream.listen(
        snapshots.add,
      );
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      expect(
        harness.useCase.providerConfig.entries.map((entry) => entry.kind),
        [
          ProviderEditorKind.local,
          ProviderEditorKind.openRouter,
          ProviderEditorKind.fireworks,
          ProviderEditorKind.genericEndpoint,
        ],
      );
      expect(
        harness.useCase.providerConfig.entries.map(
          (entry) => entry.statusLabel,
        ),
        [
          'Local models',
          'Configured',
          'API key needed',
          'Configured',
        ],
      );
      final alpha = harness.useCase.providerConfig.entry('alpha')!;
      expect(alpha.subtitle, 'Configured · https://a.test/v1');
      expect(
        (alpha.command.request.launchContext! as ModelPickerLaunchContext)
            .providerId,
        'alpha',
      );
      expect(alpha.baseUrl, Uri.parse('https://a.test/v1'));
      expect(alpha.hasApiKey, isTrue);
      expect(alpha.toString(), isNot(contains('do-not-publish')));
      expect(snapshots, isNotEmpty);
      expect(snapshots.last, harness.useCase.providerConfig);
      expect(
        snapshots.last.hashCode,
        harness.useCase.providerConfig.hashCode,
      );
      expect(harness.useCase.providerConfig.entry('missing'), isNull);
    },
  );

  test('snapshot changes when the selected model changes providers', () async {
    final harness = _Harness(roster: [_provider('alpha'), _provider('beta')]);
    final snapshots = <ProviderConfigSnapshot>[];
    final subscription = harness.useCase.rosterStream.listen(
      snapshots.add,
    );
    addTearDown(subscription.cancel);
    await pumpEventQueue();

    harness.useCase.selectModel('alpha:model-a');
    await pumpEventQueue();
    expect(snapshots.last.selectedProviderId, 'alpha');
    final alpha = snapshots.last;
    expect(alpha.deletionWarning('alpha'), contains('Chat will stop'));
    expect(alpha.deletionWarning('beta'), isNull);
    harness.rosterChanges.add(harness.roster);
    await pumpEventQueue();

    harness.useCase.selectModel('beta:model-b');
    await pumpEventQueue();
    expect(snapshots.last.selectedProviderId, 'beta');
    expect(snapshots.last, isNot(alpha));
  });
}
