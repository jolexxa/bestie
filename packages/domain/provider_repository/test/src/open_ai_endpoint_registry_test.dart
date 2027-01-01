import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show AgentRuntime, DisposeRuntimeSucceeded;
import 'package:file/memory.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider_models_store/provider_models_store.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_repository/src/open_ai_endpoint_client_factory.dart';
import 'package:test/test.dart';

final class _MockClient extends Mock implements ProviderClient {}

final class _MockModel extends Mock implements ProviderModel {}

final class _MockRuntime extends Mock implements AgentRuntime {}

OpenAiEndpointDefinition _definition(
  String id, {
  String? name,
  Uri? url,
  String? key,
}) => OpenAiEndpointDefinition(
  id: id,
  displayName: name ?? id.toUpperCase(),
  baseUrl: url ?? Uri.parse('https://endpoint.example/v1'),
  apiKey: key ?? '$id-key',
  contextWindow: 8192,
);

final class _DynamicClient {
  _DynamicClient(this.definition) {
    when(() => client.id).thenReturn(definition.id);
    displayName = definition.displayName;
    when(() => client.displayName).thenAnswer((_) => displayName);
    when(() => client.availability).thenReturn(const ProviderReady());
    when(() => client.reconfigured).thenAnswer((_) => changes.stream);
    when(client.models).thenAnswer((_) async {
      asks++;
      return ProviderModelsListed([
        ProviderModelInfo(
          id: 'model',
          name: '${definition.displayName} model',
          contextLength: definition.contextWindow,
          supportsTools: true,
        ),
      ]);
    });
    when(client.credits).thenAnswer((_) async => const CreditsUnsupported());
  }

  final OpenAiEndpointDefinition definition;
  String displayName = '';
  final client = _MockClient();
  final changes = StreamController<ProviderAvailability>.broadcast();
  int asks = 0;
}

final class _Factory extends OpenAiEndpointClientFactory {
  final clients = <String, _DynamicClient>{};
  final createdIds = <String>[];
  final configured = <OpenAiEndpointDefinition>[];

  @override
  ProviderClient create(OpenAiEndpointDefinition definition) {
    final created = _DynamicClient(definition);
    clients[definition.id] = created;
    createdIds.add(definition.id);
    return created.client;
  }

  @override
  void configure(
    ProviderClient client,
    OpenAiEndpointDefinition definition,
  ) {
    configured.add(definition);
    clients[definition.id]!.displayName = definition.displayName;
    clients[definition.id]!.changes.add(const ProviderReady());
  }

  @override
  Future<void> dispose(ProviderClient client) async {
    final id = clients.entries
        .where((entry) => entry.value.client == client)
        .map((entry) => entry.key)
        .single;
    await clients[id]!.changes.close();
  }
}

final class _Harness {
  _Harness() {
    repository = ProviderRepository(
      clients: const [],
      modelsStore: ProviderModelsStore(
        dir: '/cache',
        fileSystem: MemoryFileSystem.test(),
      ),
      openAiEndpointFactory: factory,
    );
  }

  final factory = _Factory();
  Map<String, _DynamicClient> get clients => factory.clients;
  List<String> get createdIds => factory.createdIds;
  late final ProviderRepository repository;

  List<String> get roster =>
      repository.roster.map((entry) => entry.id).toList();
}

void main() {
  test(
    'factory retargets an existing endpoint and closes its updates',
    () async {
      final requests = <http.Request>[];
      final factory = OpenAiEndpointClientFactory(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response('{"data":[]}', 200);
        }),
      );
      final client = factory.create(_definition('work'));
      expect(client.id, 'work');
      await client.models();
      factory.configure(
        client,
        _definition(
          'work',
          name: 'Office',
          url: Uri.parse('https://new.example/v1'),
          key: 'new',
        ),
      );
      expect(client.displayName, 'Office');
      await client.models();
      expect(requests.map((r) => r.url.host), [
        'endpoint.example',
        'new.example',
      ]);
      expect(requests.last.headers['Authorization'], 'Bearer new');
      final done = client.reconfigured.drain<void>();
      await factory.dispose(client);
      await done;
      factory.close();
    },
  );

  setUpAll(() {
    registerFallbackValue(
      const ProviderModelLoadRequest(
        modelId: 'model',
        contextWindow: 8192,
        maxAgents: 1,
      ),
    );
  });

  test('adds any number of independent endpoint instances', () async {
    final harness = _Harness();
    addTearDown(harness.repository.dispose);
    final rosters = <List<String>>[];
    final sub = harness.repository.rosterStream.listen(
      (entries) => rosters.add(entries.map((entry) => entry.id).toList()),
    );
    addTearDown(sub.cancel);

    harness.repository.configureOpenAiEndpoints([
      _definition('alpha'),
      _definition('beta'),
      _definition('gamma'),
    ]);
    await pumpEventQueue();

    expect(harness.roster, ['alpha', 'beta', 'gamma']);
    expect(rosters.last, ['alpha', 'beta', 'gamma']);
    final listed = await harness.repository.models();
    expect(listed.models.map((model) => model.ref.providerId), [
      'alpha',
      'beta',
      'gamma',
    ]);
    expect(harness.createdIds, ['alpha', 'beta', 'gamma']);
  });

  test('unchanged definitions do not recreate or reconfigure clients', () {
    final harness = _Harness();
    addTearDown(harness.repository.dispose);
    final definitions = [_definition('alpha'), _definition('beta')];

    harness.repository
      ..configureOpenAiEndpoints(definitions)
      ..configureOpenAiEndpoints(definitions);

    expect(harness.createdIds, ['alpha', 'beta']);
    expect(harness.factory.configured, isEmpty);
  });

  test('changed definitions reconfigure the existing client', () async {
    final harness = _Harness();
    addTearDown(harness.repository.dispose);
    harness.repository.configureOpenAiEndpoints([_definition('alpha')]);
    final original = harness.clients['alpha']!.client;

    harness.repository.configureOpenAiEndpoints([
      _definition('alpha', name: 'Renamed', key: 'new-key'),
    ]);
    await pumpEventQueue();

    expect(harness.clients['alpha']!.client, same(original));
    expect(harness.repository.roster.single.displayName, 'Renamed');
    expect(harness.factory.configured, hasLength(1));
    expect(harness.createdIds, ['alpha']);
  });

  test('removes stale clients and closes their subscriptions', () async {
    final harness = _Harness();
    addTearDown(harness.repository.dispose);
    harness.repository.configureOpenAiEndpoints([
      _definition('alpha'),
      _definition('beta'),
    ]);

    harness.repository.configureOpenAiEndpoints([_definition('beta')]);
    await pumpEventQueue();

    expect(harness.roster, ['beta']);
    expect(harness.clients['alpha']!.changes.hasListener, isFalse);
    expect(
      (await harness.repository.models()).models.single.ref.providerId,
      'beta',
    );
  });

  test('rejects unsafe and duplicate endpoint identities', () {
    final harness = _Harness();
    addTearDown(harness.repository.dispose);

    harness.repository.configureOpenAiEndpoints([
      _definition('alpha'),
      _definition('alpha', name: 'Duplicate'),
      _definition('../escape'),
      _definition('has:separator'),
      _definition('has/slash'),
    ]);

    expect(harness.roster, ['alpha']);
    expect(harness.repository.roster.single.displayName, 'ALPHA');
    expect(harness.createdIds, ['alpha']);
  });

  test('dynamic model streams add and remove provider listings', () async {
    final harness = _Harness();
    addTearDown(harness.repository.dispose);
    final snapshots = <ModelList>[];
    final sub = harness.repository.modelsStream().listen(snapshots.add);
    addTearDown(sub.cancel);
    harness.repository.configureOpenAiEndpoints([_definition('alpha')]);
    await pumpEventQueue();

    harness.repository.configureOpenAiEndpoints([
      _definition('alpha'),
      _definition('beta'),
    ]);
    await pumpEventQueue();

    expect(
      snapshots.last.models.map((model) => model.ref.providerId),
      ['alpha', 'beta'],
    );

    harness.repository.configureOpenAiEndpoints([_definition('beta')]);
    await pumpEventQueue();

    expect(
      snapshots.last.models.map((model) => model.ref.providerId),
      ['beta'],
    );
  });

  test(
    'removing the selected provider fails and releases the session',
    () async {
      final harness = _Harness();
      addTearDown(harness.repository.dispose);
      final runtime = _MockRuntime();
      when(
        runtime.dispose,
      ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
      final model = _MockModel();
      when(() => model.contextWindow).thenReturn(8192);
      when(() => model.maxAgents).thenReturn(2);
      when(() => model.deviceBytes).thenReturn(null);
      when(() => model.runtime).thenReturn(runtime);
      when(() => model.lost).thenAnswer(
        (_) => Completer<ProviderFailure>().future,
      );
      when(
        model.release,
      ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
      final original = harness.clients;
      harness.repository.configureOpenAiEndpoints([_definition('alpha')]);
      when(
        () => original['alpha']!.client.load(any<ProviderModelLoadRequest>()),
      ).thenAnswer(
        (_) => ProviderModelLoad.settled(ProviderModelLoaded(model)),
      );
      harness.repository.configure(
        const ProviderSettings(
          model: ProviderModelRef(providerId: 'alpha', modelId: 'model'),
          maxAgents: 2,
        ),
      );
      await pumpEventQueue();
      expect(harness.repository.status, isA<ProviderStatusReady>());

      harness.repository.configureOpenAiEndpoints(const []);
      await pumpEventQueue();

      final status = harness.repository.status as ProviderStatusFailed;
      expect(status.failure.message, 'No provider is called "alpha".');
      verify(runtime.dispose).called(1);
      verify(model.release).called(1);
    },
  );

  test('stale model answers do not repopulate a removed provider', () async {
    final harness = _Harness();
    addTearDown(harness.repository.dispose);
    final pending = Completer<ProviderModelsResult>();
    harness.repository.configureOpenAiEndpoints([_definition('alpha')]);
    when(harness.clients['alpha']!.client.models).thenAnswer(
      (_) => pending.future,
    );
    final models = harness.repository.modelsStream().listen((_) {});
    addTearDown(models.cancel);
    await pumpEventQueue();

    harness.repository.configureOpenAiEndpoints(const []);
    pending.complete(
      const ProviderModelsListed([
        ProviderModelInfo(
          id: 'stale',
          name: 'Stale',
          contextLength: 8192,
          supportsTools: true,
        ),
      ]),
    );
    await pumpEventQueue();

    expect(harness.roster, isEmpty);
    expect((await harness.repository.models()).models, isEmpty);
  });
}
