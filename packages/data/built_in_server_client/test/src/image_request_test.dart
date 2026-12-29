import 'dart:convert';
import 'dart:typed_data';

import 'package:built_in_server_client/src/bestie_server_dialect.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:test/test.dart';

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
            arguments: {},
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
