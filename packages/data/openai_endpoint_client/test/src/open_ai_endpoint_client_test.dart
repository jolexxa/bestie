import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openai_endpoint_client/openai_endpoint_client.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:test/test.dart';

final Uri _url = Uri.parse('http://localhost:8080/v1');

const _fallbackContextWindow = 8192;

void main() {
  late List<http.Request> requests;

  setUp(() {
    requests = [];
  });

  OpenAiEndpointClient clientFor(
    http.Response Function(http.Request request) respond,
  ) => OpenAiEndpointClient(
    client: MockClient((request) async {
      requests.add(request);
      return respond(request);
    }),
  );

  OpenAiEndpointClient connectionFor(
    http.Response Function(http.Request request) respond, {
    String? apiKey = 'local-key',
    Uri? baseUrl,
  }) => clientFor(respond)
    ..configure(
      OpenAiEndpointSettings(
        baseUrl: baseUrl ?? _url,
        apiKey: apiKey,
        contextWindow: _fallbackContextWindow,
      ),
    );

  http.Response Function(http.Request) json(Object? body, {int status = 200}) =>
      (_) => http.Response(jsonEncode(body), status);

  test('renaming a configured endpoint preserves availability', () async {
    final connection = connectionFor(json({}));
    final events = <ProviderAvailability>[];
    final sub = connection.reconfigured.listen(events.add);
    connection
      ..displayName = 'Laptop'
      ..displayName = 'Laptop';
    await connection.dispose();
    connection.displayName = 'Late';
    expect(connection.displayName, 'Laptop');
    expect(events.single, isA<ProviderReady>());
    expect(requests, isEmpty);
    await sub.cancel();
  });

  test('is named for the palette', () {
    final client = clientFor((_) => throw StateError('no calls'));

    expect(client.id, 'custom');
    expect(client.displayName, 'Custom endpoint');
  });

  test('supports independent provider instance identities', () {
    final first = OpenAiEndpointClient(
      client: MockClient((_) => throw StateError('no calls')),
      id: 'alpha',
      displayName: 'Alpha',
    );
    final second = OpenAiEndpointClient(
      client: MockClient((_) => throw StateError('no calls')),
      id: 'beta',
      displayName: 'Beta',
    );

    expect((first.id, first.displayName), ('alpha', 'Alpha'));
    expect((second.id, second.displayName), ('beta', 'Beta'));
  });

  group('without an address', () {
    const noUrl = ProviderRejected('Custom endpoint URL is not set.');

    test('is not set up', () {
      expect(
        clientFor((_) => throw StateError('no calls')).availability,
        const ProviderNotSetUp(noUrl),
      );
    });

    test('lists nothing and serves no model', () async {
      final client = clientFor((_) => throw StateError('no calls'));

      expect((await client.models() as ProviderModelsListed).models, isEmpty);
      final load = client.load(
        const ProviderModelLoadRequest(
          modelId: 'm',
          contextWindow: 8192,
          maxAgents: 1,
        ),
      );
      expect((await load.result as ProviderModelLoadFailed).failure, noUrl);
      expect(requests, isEmpty);
    });
  });

  test('stops reporting configuration after disposal', () async {
    final client = clientFor((_) => throw StateError('no calls'));
    await client.dispose();

    client.configure(OpenAiEndpointSettings(baseUrl: _url));

    expect(client.reconfigured, emitsDone);
  });

  group('configure', () {
    test('makes it ready and reports each change', () async {
      final client = clientFor((_) => throw StateError('no calls'));
      final reported = <ProviderAvailability>[];
      final listening = client.reconfigured.listen(reported.add);

      client
        ..configure(OpenAiEndpointSettings(baseUrl: _url))
        ..configure(OpenAiEndpointSettings(baseUrl: _url))
        ..configure(OpenAiEndpointSettings.unset);
      await pumpEventQueue();

      expect(reported, const [
        ProviderReady(),
        ProviderNotSetUp(ProviderRejected('Custom endpoint URL is not set.')),
      ]);
      await listening.cancel();
    });
  });

  test('has no credits', () async {
    final connection = connectionFor(json(const {'data': <Object?>[]}));

    expect(await connection.credits(), isA<CreditsUnsupported>());
  });

  test('serves the requested model from its own address at once', () async {
    final connection = connectionFor(json(const {'data': <Object?>[]}));

    final load = connection.load(
      const ProviderModelLoadRequest(
        modelId: 'llama-3.1-8b',
        contextWindow: 131072,
        maxAgents: 3,
      ),
    );

    expect(await load.progress.toList(), isEmpty);
    final model = (await load.result as ProviderModelLoaded).model;
    expect(model, isA<HostedProviderModel>());
    final runtime = model.runtime as CompletionAgentRuntime;
    expect(runtime.options.modelId, 'llama-3.1-8b');
    expect(runtime.options.contextWindow, 131072);
    expect(runtime.options.maxAgents, 3);
    final client = runtime.client as OpenAiCompletionClient;
    expect(client.baseUrl, _url);
    expect(client.apiKey, 'local-key');
    expect(client.dialect, isA<StandardOpenAiDialect>());
    expect(model.contextWindow, 131072);
    expect(model.maxAgents, 3);
    expect(requests, isEmpty);
  });

  group('models', () {
    test(
      'lists ids with the context the server reports, else the fallback',
      () async {
        final connection = connectionFor(
          json(const {
            'data': [
              {'id': 'accounts/fireworks/models/kimi', 'object': 'model'},
              {
                'id': 'llama-3.1-8b',
                'meta': {'n_ctx_train': 131072, 'n_params': 8000000000},
              },
              {'id': 'gateway-model', 'context_length': 32768},
              {'id': 'odd-model', 'meta': 'nope', 'context_length': 'big'},
            ],
          }),
        );

        final result = await connection.models();

        expect((result as ProviderModelsListed).models, const [
          ProviderModelInfo(
            id: 'accounts/fireworks/models/kimi',
            name: 'accounts/fireworks/models/kimi',
            contextLength: _fallbackContextWindow,
            supportsTools: true,
          ),
          ProviderModelInfo(
            id: 'llama-3.1-8b',
            name: 'llama-3.1-8b',
            contextLength: 131072,
            supportsTools: true,
          ),
          ProviderModelInfo(
            id: 'gateway-model',
            name: 'gateway-model',
            contextLength: 32768,
            supportsTools: true,
          ),
          ProviderModelInfo(
            id: 'odd-model',
            name: 'odd-model',
            contextLength: _fallbackContextWindow,
            supportsTools: true,
          ),
        ]);
        final sent = requests.single;
        expect(
          sent.url,
          Uri.parse('http://localhost:8080/v1/models'),
        );
        expect(sent.headers['Authorization'], 'Bearer local-key');
      },
    );

    test(
      'decodes extended catalog metadata when an endpoint provides it',
      () async {
        final connection = connectionFor(
          json({
            'data': [
              {
                'id': 'catalog-model',
                'name': 'Catalog Model',
                'max_model_len': 65536,
                'metadata': {
                  'display_name': 'Ignored when name exists',
                  'capabilities': {'tools': false, 'reasoning': true},
                  'reasoning': {
                    'mandatory': false,
                    'supported_efforts': ['high', 'low', 'none'],
                    'default_effort': 'high',
                  },
                  'pricing': {
                    'input_per_million': 0.15,
                    'output_per_million': 0.6,
                  },
                  'limits': {'max_context_length': 1048560},
                },
              },
            ],
          }),
        );

        final models =
            (await connection.models() as ProviderModelsListed).models;

        expect(models, const [
          ProviderModelInfo(
            id: 'catalog-model',
            name: 'Catalog Model',
            contextLength: 1048560,
            supportsTools: false,
            reasoning: ProviderReasoningEfforts(
              efforts: ['low', 'high'],
              canDisable: true,
              defaultEffort: 'high',
            ),
            promptPricePerToken: 0.00000015,
            completionPricePerToken: 0.0000006,
          ),
        ]);
      },
    );

    test('uses catalog display names and simpler reasoning variants', () async {
      final connection = connectionFor(
        json({
          'data': [
            {
              'id': 'toggle',
              'metadata': {
                'display_name': 'Toggle',
                'capabilities': {'reasoning': true},
              },
            },
            {
              'id': 'optional',
              'metadata': {
                'capabilities': {'reasoning': true},
                'reasoning': {'default_enabled': true},
              },
            },
            {
              'id': 'always',
              'metadata': {
                'capabilities': {'reasoning': true},
                'reasoning': {
                  'mandatory': true,
                  'supported_efforts': <Object?>[],
                },
              },
            },
          ],
        }),
      );

      final models = (await connection.models() as ProviderModelsListed).models;

      expect(models[0].name, 'Toggle');
      expect(models[0].reasoning, const ProviderReasoningToggle());
      expect(
        models[1].reasoning,
        const ProviderReasoningToggle(enabledByDefault: true),
      );
      expect(models[2].reasoning, const ProviderReasoningFixed());
      expect(models.every((model) => model.supportsTools), isTrue);
    });

    test(
      'joins the models path and sends no key when it has none',
      () async {
        final connection = connectionFor(
          json(const {'data': <Object?>[]}),
          apiKey: null,
          baseUrl: Uri.parse('http://localhost:8080/v1/'),
        );

        await connection.models();

        expect(
          requests.single.url,
          Uri.parse('http://localhost:8080/v1/models'),
        );
        expect(requests.single.headers.containsKey('Authorization'), isFalse);
      },
    );

    test('maps HTTP status codes to failure kinds', () async {
      final expectations = <int, ProviderFailure Function(String)>{
        401: ProviderAuthFailed.new,
        403: ProviderAuthFailed.new,
        429: ProviderRateLimited.new,
        500: ProviderServerFailed.new,
        503: ProviderServerFailed.new,
        404: ProviderRejected.new,
      };
      for (final entry in expectations.entries) {
        final connection = connectionFor(json(const {}, status: entry.key));

        final result = await connection.models();

        final failure = (result as ProviderModelsFailed).failure;
        expect(
          failure,
          entry.value('HTTP ${entry.key} listing models.'),
          reason: '${entry.key}',
        );
      }
    });

    test('reports transport errors as network failures', () async {
      final connection = connectionFor(
        (_) => throw http.ClientException('connection refused'),
      );

      final result = await connection.models();

      expect(
        (result as ProviderModelsFailed).failure,
        const ProviderUnreachable('connection refused'),
      );
    });

    test('reports unreadable bodies as malformed responses', () async {
      final bodies = [
        'not json',
        '{"data": "nope"}',
        '{"models": []}',
        '{"data": [{"name": "no id"}]}',
      ];
      for (final body in bodies) {
        final connection = connectionFor((_) => http.Response(body, 200));

        final result = await connection.models();

        final failure = (result as ProviderModelsFailed).failure;
        expect(failure, isA<ProviderResponseMalformed>(), reason: body);
        expect(failure.message, startsWith('Unreadable model list: '));
      }
    });
  });
}
