import 'dart:convert';
import 'dart:typed_data';

import 'package:built_in_server_client/src/bestie_server_dialect.dart';
import 'package:built_in_server_client/src/built_in_prompt_measurer.dart';
import 'package:built_in_server_client/src/models/built_in_server_connection.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Authority extends Mock implements LaunchAuthority {}

const _ready = ModelReady(
  identity: LocalLoadIdentity(
    localId: 'vision',
    profileId: ModelProfileId.qwen4exp,
    revision: 'model',
    projector: ProjectorIdentity(id: 'encoder', revision: 'projector'),
  ),
  contextSize: 8192,
  maxAgents: 2,
  deviceBytes: 0,
  placement: ProjectorPlacement.cpu,
);
const _primary = AgentIdentity(id: 'p', kind: AgentIdentityKind.primary);

void main() {
  final image = PromptImage(Uint8List.fromList([255, 216, 255]));
  final request = CompletionRequest(
    model: 'vision',
    agent: _primary,
    messages: [
      const CompletionUserMessage('read the image'),
      const CompletionAssistantMessage(
        text: '',
        toolCalls: [
          CompletionToolCall(
            id: 'call',
            name: 'view_image',
            rawArguments: '{}',
          ),
        ],
      ),
      CompletionToolResultMessage.parts(
        toolCallId: 'call',
        name: 'view_image',
        parts: [
          const PromptText('before'),
          image,
          const PromptText('after'),
        ],
      ),
    ],
  );
  OpenAiCompletionClient client({
    ModelReady? ready,
    http.Client Function()? factory,
  }) => OpenAiCompletionClient(
    baseUrl: Uri.parse('http://127.0.0.1:8000/v1'),
    dialect: BestieServerDialect(ready: ready),
    headers: const {bestieOwnerHeader: 'owner'},
    clientFactory: factory ?? () => fail('unexpected send'),
  );

  test('measurement sends identical image parts and model identity', () async {
    final sent = <http.Request>[];
    http.Client factory() => MockClient((post) async {
      sent.add(post);
      return http.Response(
        jsonEncode({
          bestiePromptTokensField: 123,
          bestieEffectiveLimitField: 256,
        }),
        post.url.path == bestieMeasurePath ? 200 : 400,
      );
    });
    BuiltInPromptMeasurer measurer(ModelReady? ready) => BuiltInPromptMeasurer(
      endpoint: MeasurementEndpoint(
        const BuiltInServerAttached(ownerToken: 'owner', port: 8000, pid: 1),
      ),
      dialect: BestieServerDialect(ready: ready),
      clientFactory: factory,
      timeout: const Duration(seconds: 3),
    );
    expect(
      await measurer(
        null,
      ).measure(request, cancellationToken: CancellationToken.none),
      isA<MeasurementUnavailable>(),
    );
    expect(sent, isEmpty);
    final counter = measurer(_ready);
    final source = CancellationTokenSource();
    final pending = counter.measure(request, cancellationToken: source.token);
    source.cancel();
    expect(await pending, isA<MeasurementUnavailable>());
    final count = await counter.measure(
      request,
      cancellationToken: CancellationToken.none,
    );
    expect(count, isA<ExactTokenCount>());
    final post = sent.single;
    expect(post.url.path, bestieMeasurePath);
    expect(post.headers[bestieOwnerHeader], 'owner');
    expect(post.headers[bestieImageHeader], _ready.identity.imageLoadTag);
    expect(post.headers[bestieAgentHeader], 'p');
    await client(
      ready: _ready,
      factory: factory,
    ).complete(request).drain<void>();
    expect(sent.last.url.path, '/v1/chat/completions');
    expect(post.bodyBytes, sent.last.bodyBytes);
  });

  test(
    'image measurement rechecks its own permit after serialization',
    () async {
      final trace = <String>[];
      final counter = BuiltInPromptMeasurer(
        endpoint: MeasurementEndpoint(
          const BuiltInServerAttached(ownerToken: 'owner', port: 8000, pid: 1),
        ),
        dialect: BestieServerDialect(ready: _ready),
        clientFactory: () => MockClient((post) async {
          trace.add('sent');
          return http.Response(
            jsonEncode({
              bestiePromptTokensField: 123,
              bestieEffectiveLimitField: 256,
            }),
            200,
          );
        }),
        timeout: const Duration(seconds: 3),
      );
      final authority = _Authority();
      when(() => authority.current).thenReturn(true);
      final revoked = LaunchPermit(authority);
      final count = counter.measure(
        request,
        cancellationToken: CancellationToken.none,
        permit: revoked,
      );
      verifyNever(() => authority.current);
      when(() => authority.current).thenAnswer((_) {
        trace.add('check');
        return false;
      });
      expect(await count, isA<MeasurementUnavailable>());
      expect(trace, ['check']);
      expect(revoked.refused, isTrue);
      when(() => authority.current).thenAnswer((_) {
        trace.add('fresh');
        return true;
      });
      final fresh = LaunchPermit(authority);
      expect(
        await counter.measure(
          request,
          cancellationToken: CancellationToken.none,
          permit: fresh,
        ),
        isA<ExactTokenCount>(),
      );
      expect(fresh.consume(), isFalse);
      expect(trace, ['check', 'fresh', 'sent']);
    },
  );

  test('encodes user images but rejects a body over the wire budget', () async {
    final dialect = BestieServerDialect(ready: _ready);
    final input = CompletionRequest(
      model: 'vision',
      agent: _primary,
      messages: [
        CompletionUserMessage.parts([image]),
      ],
    );
    final result = await dialect.encodeImages(input, {}) as OpenAiImageBody;
    expect(utf8.decode(result.bytes), contains('"role":"user"'));
    final rejected = await dialect.encodeImages(input, {
      'extra': 'a' * maxChatBodyBytes,
    });
    expect(rejected, isA<OpenAiImageRejected>());
  });

  test(
    'sends the loaded identity and preserves image admission counts',
    () async {
      final local = client(
        ready: _ready,
        factory: () => MockClient((sent) async {
          expect(sent.url.path, '/v1/chat/completions');
          expect(sent.headers[bestieOwnerHeader], 'owner');
          expect(sent.headers[bestieAgentHeader], 'p');
          expect(sent.headers[bestieImageHeader], _ready.identity.imageLoadTag);
          expect(sent.followRedirects, isFalse);
          final body = jsonDecode(sent.body) as Map<String, Object?>;
          final messages = body['messages']! as List<Object?>;
          expect(messages.first, {'role': 'user', 'content': 'read the image'});
          expect(messages.last, {
            'role': 'tool',
            'tool_call_id': 'call',
            'name': 'view_image',
            'content': [
              {'type': 'text', 'text': 'before'},
              {
                'type': 'bestie_image',
                'media_type': 'image/jpeg',
                'data': '/9j/',
              },
              {'type': 'text', 'text': 'after'},
            ],
          });
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'context_length_exceeded',
                'message': 'compact',
              },
              bestiePromptTokensField: 123,
              bestieEffectiveLimitField: 100,
            }),
            400,
          );
        }),
      );
      final failure =
          (await local.complete(request).single as CompletionFailed).failure;
      expect(failure.promptTokens, 123);
      expect(failure.effectiveLimit, 100);
    },
  );

  test(
    'refuses missing capability, invalid data and excess images before sending',
    () async {
      expect(await client().complete(request).single, isA<CompletionFailed>());
      final local = client(ready: _ready);
      for (final parts in [
        [PromptImage(Uint8List(3))],
        List.filled(9, image),
      ]) {
        final rejected =
            await local
                    .complete(
                      CompletionRequest(
                        model: 'vision',
                        agent: _primary,
                        messages: [CompletionUserMessage.parts(parts)],
                      ),
                    )
                    .single
                as CompletionFailed;
        expect(rejected.failure.kind, CompletionFailureKind.badRequest);
        expect(rejected.failure.promptTokens, isNull);
      }
    },
  );

  test('cancelling encoding opens no connection', () async {
    final local = client(ready: _ready);
    final event = await local
        .complete(
          request,
          cancellationToken: (CancellationTokenSource()..cancel()).token,
        )
        .single;
    expect(
      (event as CompletionFailed).failure.kind,
      CompletionFailureKind.cancelled,
    );
  });
}
