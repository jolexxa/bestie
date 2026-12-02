import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neuralwatt_client/neuralwatt_client.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:test/test.dart';

final Uri _url = Uri.parse('http://localhost:8080/v1');

void main() {
  late List<http.Request> requests;

  setUp(() => requests = []);

  NeuralwattClient clientFor(
    http.Response Function(http.Request request) respond,
  ) => NeuralwattClient(
    client: MockClient((request) async {
      requests.add(request);
      return respond(request);
    }),
    baseUrl: _url,
  );

  NeuralwattClient connectionFor(
    http.Response Function(http.Request request) respond,
  ) =>
      clientFor(respond)..configure(const NeuralwattSettings(apiKey: 'nw-key'));

  http.Response Function(http.Request) json(Object? body, {int status = 200}) =>
      (_) => http.Response(jsonEncode(body), status);

  test('is named for the palette', () {
    final client = clientFor((_) => throw StateError('no calls'));

    expect(client.id, 'neuralwatt');
    expect(client.displayName, 'Neuralwatt');
  });

  group('without a key', () {
    const noKey = ProviderAuthFailed('No Neuralwatt API key configured.');

    test('is not set up', () {
      expect(
        clientFor((_) => throw StateError('no calls')).availability,
        const ProviderNotSetUp(noKey),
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
      expect((await load.result as ProviderModelLoadFailed).failure, noKey);
      expect(requests, isEmpty);
    });
  });

  test('makes configuration changes available immediately', () async {
    final client = clientFor((_) => throw StateError('no calls'));
    final reported = <ProviderAvailability>[];
    final listening = client.reconfigured.listen(reported.add);

    client
      ..configure(const NeuralwattSettings(apiKey: 'nw-key'))
      ..configure(const NeuralwattSettings(apiKey: 'nw-key'))
      ..configure(NeuralwattSettings.unset);
    await pumpEventQueue();

    expect(reported, const [
      ProviderReady(),
      ProviderNotSetUp(ProviderAuthFailed('No Neuralwatt API key configured.')),
    ]);
    await listening.cancel();
  });

  test('has no credits integration', () async {
    expect(
      await connectionFor(json(const {'data': <Object?>[]})).credits(),
      isA<CreditsUnsupported>(),
    );
  });

  test('serves the requested model through OpenAI chat completions', () async {
    final client = NeuralwattClient(
      client: MockClient((_) => throw StateError('no calls')),
    )..configure(const NeuralwattSettings(apiKey: 'nw-key'));

    final load = client.load(
      const ProviderModelLoadRequest(
        modelId: 'nw-flash',
        contextWindow: 1048560,
        maxAgents: 3,
      ),
    );

    expect(await load.progress.toList(), isEmpty);
    final model = (await load.result as ProviderModelLoaded).model;
    expect(model, isA<HostedProviderModel>());
    final runtime = model.runtime as CompletionAgentRuntime;
    expect(runtime.options.modelId, 'nw-flash');
    expect(runtime.options.contextWindow, 1048560);
    expect(runtime.options.maxAgents, 3);
    final completion = runtime.client as OpenAiCompletionClient;
    expect(
      completion.baseUrl,
      Uri.parse('https://api.neuralwatt.com/v1'),
    );
    expect(completion.apiKey, 'nw-key');
    expect(completion.dialect, isA<StandardOpenAiDialect>());
    expect(model.contextWindow, 1048560);
    expect(model.maxAgents, 3);
  });

  group('models', () {
    test('lists chat models with their published capabilities', () async {
      final connection = connectionFor(
        json({
          'data': [
            {
              'id': 'nw-flash',
              'max_model_len': 999,
              'metadata': {
                'display_name': 'Neuralwatt Flash',
                'capabilities': {'tools': true, 'reasoning': true},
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
              'architecture': {
                'output_modalities': ['text'],
              },
            },
            {
              'id': 'mammoth-1',
              'architecture': {
                'output_modalities': ['decisions'],
              },
            },
          ],
        }),
      );

      final result = await connection.models();

      expect((result as ProviderModelsListed).models, const [
        ProviderModelInfo(
          id: 'nw-flash',
          name: 'Neuralwatt Flash',
          contextLength: 1048560,
          supportsTools: true,
          reasoning: ProviderReasoningEfforts(
            efforts: ['low', 'high'],
            canDisable: true,
            defaultEffort: 'high',
          ),
          promptPricePerToken: 0.00000015,
          completionPricePerToken: 0.0000006,
        ),
      ]);
      expect(requests.single.url, Uri.parse('http://localhost:8080/v1/models'));
      expect(requests.single.headers['Authorization'], 'Bearer nw-key');
    });

    test('uses catalog fallbacks and recognizes simpler reasoning', () async {
      final connection = connectionFor(
        json({
          'data': [
            {'id': 'minimal'},
            {
              'id': 'toggle',
              'metadata': {
                'capabilities': {'reasoning': true},
              },
            },
            {
              'id': 'on-off',
              'metadata': {
                'capabilities': {'reasoning': true},
                'reasoning': {
                  'mandatory': false,
                  'default_enabled': true,
                  'supported_efforts': ['none'],
                  'default_effort': 'none',
                },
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

      expect(models, const [
        ProviderModelInfo(id: 'minimal', name: 'minimal', supportsTools: false),
        ProviderModelInfo(
          id: 'toggle',
          name: 'toggle',
          supportsTools: false,
          reasoning: ProviderReasoningToggle(),
        ),
        ProviderModelInfo(
          id: 'on-off',
          name: 'on-off',
          supportsTools: false,
          reasoning: ProviderReasoningToggle(enabledByDefault: true),
        ),
        ProviderModelInfo(
          id: 'always',
          name: 'always',
          supportsTools: false,
          reasoning: ProviderReasoningFixed(),
        ),
      ]);
    });

    test('keeps entries with unusual optional metadata', () async {
      final connection = connectionFor(
        json({
          'data': [
            {
              'id': 'odd',
              'metadata': {
                'display_name': '',
                'capabilities': 'unknown',
                'pricing': {'input_per_million': 'unknown'},
                'limits': {'max_context_length': 'unknown'},
                'reasoning': 'unknown',
              },
              'architecture': {'output_modalities': 'unknown'},
            },
            {
              'id': 'disabled-effort',
              'metadata': {
                'capabilities': {'reasoning': true},
                'reasoning': {
                  'mandatory': true,
                  'default_enabled': false,
                  'supported_efforts': ['none'],
                  'default_effort': null,
                },
              },
            },
          ],
        }),
      );

      final models = (await connection.models() as ProviderModelsListed).models;

      expect(models[0].name, 'odd');
      expect(models[0].contextLength, isNull);
      expect(models[0].supportsTools, isFalse);
      expect(models[0].promptPricePerToken, isNull);
      expect(models[0].reasoning, isNull);
      expect(
        models[1].reasoning,
        const ProviderReasoningToggle(enabledByDefault: false),
      );
    });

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
          entry.value('HTTP ${entry.key} listing Neuralwatt models.'),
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
        '{"data": ["model"]}',
        '[]',
      ];
      for (final body in bodies) {
        final connection = connectionFor((_) => http.Response(body, 200));

        final result = await connection.models();

        final failure = (result as ProviderModelsFailed).failure;
        expect(failure, isA<ProviderResponseMalformed>(), reason: body);
        expect(
          failure.message,
          startsWith('Unreadable Neuralwatt model list: '),
        );
      }
    });
  });
}
