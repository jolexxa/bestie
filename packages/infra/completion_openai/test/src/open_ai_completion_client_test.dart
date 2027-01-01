import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:completion_openai/completion_openai.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class MockHttpClient extends Mock implements http.Client {}

class _Authority extends Mock implements LaunchAuthority {}

class _ImageDialect extends Mock implements OpenAiDialect, OpenAiImageDialect {}

class _ErrorDialect extends Mock implements OpenAiDialect, OpenAiErrorDialect {}

class MockOpenAiDialect extends Mock implements OpenAiDialect {}

class _FakeBaseRequest extends Fake implements http.BaseRequest {}

String _sse(List<Map<String, Object?>> chunks, {bool done = true}) {
  final buffer = StringBuffer();
  for (final chunk in chunks) {
    buffer.write('data: ${jsonEncode(chunk)}\n\n');
  }
  if (done) {
    buffer.write('data: [DONE]\n\n');
  }
  return buffer.toString();
}

Map<String, Object?> _chunk({
  String? content,
  String? reasoningContent,
  String? reasoning,
  List<Map<String, Object?>>? toolCalls,
  String? finishReason,
  Map<String, Object?>? usage,
  int? predicted,
  Map<String, Object?>? promptProgress,
  bool withChoice = true,
}) => {
  'id': 'chatcmpl-1',
  'object': 'chat.completion.chunk',
  'model': 'test/model',
  if (withChoice)
    'choices': [
      {
        'index': 0,
        'delta': {
          'content': ?content,
          'reasoning_content': ?reasoningContent,
          'reasoning': ?reasoning,
          'tool_calls': ?toolCalls,
        },
        'finish_reason': finishReason,
      },
    ]
  else
    'choices': <Object?>[],
  'usage': ?usage,
  if (predicted != null) 'timings': {'predicted_n': predicted},
  'prompt_progress': ?promptProgress,
};

const _primary = AgentIdentity(
  id: 'primary:1',
  kind: AgentIdentityKind.primary,
);

const _helper = AgentIdentity(
  id: 'subagent:2',
  kind: AgentIdentityKind.subagent,
);

CompletionRequest _requestFrom(AgentIdentity agent) => CompletionRequest(
  model: 'test/model',
  messages: const [CompletionUserMessage('hi')],
  agent: agent,
);

const _usage = {
  'prompt_tokens': 10,
  'completion_tokens': 5,
  'total_tokens': 15,
};

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeBaseRequest());
    registerFallbackValue(_requestFrom(_primary));
  });

  final baseUrl = Uri.parse('https://example.test/v1');
  test(
    'rejects images before opening even a localhost custom endpoint',
    () async {
      final client = OpenAiCompletionClient(
        baseUrl: Uri.parse('http://127.0.0.1:8000/v1'),
        clientFactory: () => fail('opened a hosted client'),
        dialect: MockOpenAiDialect(),
      );
      final image = PromptImage(Uint8List(3));
      for (final message in [
        CompletionUserMessage.parts([image]),
        CompletionToolResultMessage.parts(
          toolCallId: 'c',
          name: 'view_image',
          parts: [image],
        ),
      ]) {
        final event = await client
            .complete(CompletionRequest(model: 'm', messages: [message]))
            .single;
        expect(
          (event as CompletionFailed).failure.kind,
          CompletionFailureKind.badRequest,
        );
      }
    },
  );

  test(
    'image rejection keeps its cause without opening a connection',
    () async {
      final request = CompletionRequest(
        model: 'vision',
        messages: [
          CompletionUserMessage.parts([PromptImage(Uint8List(1))]),
        ],
      );
      const failure = CompletionFailure(
        kind: CompletionFailureKind.badRequest,
        message: 'Invalid image',
      );
      final dialect = _ImageDialect();
      when(() => dialect.extensionsFor(request)).thenReturn(
        const OpenAiExtensions(),
      );
      when(() => dialect.encodeImages(request, any())).thenAnswer(
        (_) async => const OpenAiImageRejected(failure),
      );
      final client = OpenAiCompletionClient(
        baseUrl: baseUrl,
        dialect: dialect,
        clientFactory: () => fail('Opened a connection for a rejected image'),
      );
      expect(
        await client.complete(request).single,
        const CompletionFailed(failure),
      );
    },
  );

  test('withdrawal while encoding prevents image and fallback sends', () async {
    final request = CompletionRequest(
      model: 'vision',
      messages: [
        CompletionUserMessage.parts([PromptImage(Uint8List(1))]),
      ],
    );
    final dialect = _ImageDialect();
    when(
      () => dialect.extensionsFor(request),
    ).thenReturn(const OpenAiExtensions());
    final authority = _Authority();
    final transport = MockHttpClient();
    final client = OpenAiCompletionClient(
      baseUrl: baseUrl,
      dialect: dialect,
      clientFactory: () => transport,
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      final encoding = Completer<OpenAiImageResult>();
      when(
        () => dialect.encodeImages(request, any()),
      ).thenAnswer((_) => encoding.future);
      when(() => authority.current).thenReturn(true);
      final sent = client
          .complete(request, permit: LaunchPermit(authority))
          .single;
      await pumpEventQueue();
      verifyNever(() => authority.current);
      when(() => authority.current).thenReturn(false);
      encoding.complete(OpenAiImageBody(utf8.encode('{}')));
      expect(
        ((await sent) as CompletionFailed).failure.kind,
        CompletionFailureKind.cancelled,
      );
      verifyNever(() => transport.send(any()));
      verify(() => authority.current).called(1);
    }
  });

  test(
    'handoff consumes permission before sending and forbids replay',
    () async {
      final trace = <String>[];
      final authority = _Authority();
      when(() => authority.current).thenAnswer((_) {
        trace.add('authorized');
        return true;
      });
      final permit = LaunchPermit(authority);
      final client = OpenAiCompletionClient(
        baseUrl: baseUrl,
        clientFactory: () => MockClient((sent) async {
          trace.add('sent');
          expect(sent.followRedirects, isFalse);
          return http.Response(_sse([_chunk(finishReason: 'stop')]), 200);
        }),
      );
      final request = _requestFrom(_primary);
      expect(
        await client.complete(request, permit: permit).last,
        isA<CompletionFinished>(),
      );
      final denied = await client.complete(request, permit: permit).single;
      expect(
        (denied as CompletionFailed).failure.kind,
        CompletionFailureKind.cancelled,
      );
      expect(trace, ['authorized', 'sent']);
    },
  );

  test(
    'a structured body keeps plain text, SSE and cancellation semantics',
    () async {
      final imageRequest = CompletionRequest(
        model: 'm',
        messages: [
          CompletionUserMessage.parts([PromptImage(Uint8List(1))]),
        ],
      );
      final dialect = _ImageDialect();
      when(
        () => dialect.extensionsFor(imageRequest),
      ).thenReturn(const OpenAiExtensions());
      final body = utf8.encode(
        jsonEncode(
          OpenAiChatBody.textMessage(const CompletionUserMessage('a')),
        ),
      );
      when(
        () => dialect.encodeImages(imageRequest, any()),
      ).thenAnswer((_) async => OpenAiImageBody(body));
      final client = OpenAiCompletionClient(
        baseUrl: baseUrl,
        dialect: dialect,
        clientFactory: () => MockClient((sent) async {
          expect(sent.bodyBytes, body);
          return http.Response(
            _sse([_chunk(content: 'ok', finishReason: 'stop')]),
            200,
          );
        }),
      );
      final events = await client.complete(imageRequest).toList();
      expect((events.first as CompletionTextDelta).text, 'ok');
      expect(events.last, isA<CompletionFinished>());
      final wait = Completer<OpenAiImageResult>();
      when(
        () => dialect.encodeImages(imageRequest, any()),
      ).thenAnswer((_) => wait.future);
      final cancellation = CancellationTokenSource();
      final stopped = client
          .complete(imageRequest, cancellationToken: cancellation.token)
          .single;
      await pumpEventQueue();
      cancellation.cancel();
      expect(
        ((await stopped) as CompletionFailed).failure.kind,
        CompletionFailureKind.cancelled,
      );
      wait.complete(OpenAiImageBody(body));
    },
  );

  const request = CompletionRequest(
    model: 'test/model',
    messages: [CompletionUserMessage('hi')],
  );

  late List<http.BaseRequest> requests;
  late List<String> bodies;

  setUp(() {
    requests = [];
    bodies = [];
  });

  OpenAiCompletionClient clientFor({
    required Future<http.StreamedResponse> Function(http.BaseRequest) respond,
    String? apiKey = 'sk-test',
    Map<String, String> headers = const {},
    OpenAiDialect dialect = const StandardOpenAiDialect(),
  }) => OpenAiCompletionClient(
    baseUrl: baseUrl,
    apiKey: apiKey,
    headers: headers,
    dialect: dialect,
    clientFactory: () => MockClient.streaming((request, bodyStream) async {
      requests.add(request);
      bodies.add(await bodyStream.bytesToString());
      return respond(request);
    }),
  );

  Future<http.StreamedResponse> Function(http.BaseRequest) streamBody(
    String body, {
    int status = 200,
  }) =>
      (_) async => http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
        headers: const {'content-type': 'text/event-stream'},
      );

  test('keeps the address, key, headers, and dialect it serves with', () {
    final dialect = MockOpenAiDialect();
    final client = OpenAiCompletionClient(
      baseUrl: baseUrl,
      apiKey: 'sk',
      headers: const {'X-Title': 'bestie'},
      dialect: dialect,
      clientFactory: http.Client.new,
    );

    expect(client.baseUrl, baseUrl);
    expect(client.apiKey, 'sk');
    expect(client.headers, const {'X-Title': 'bestie'});
    expect(client.dialect, dialect);
  });

  test('speaks the base protocol unless told otherwise', () {
    final client = OpenAiCompletionClient(
      baseUrl: baseUrl,
      clientFactory: http.Client.new,
    );

    expect(client.dialect, isA<StandardOpenAiDialect>());
  });

  group('complete', () {
    test('streams text deltas, usage and the stop reason', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(content: 'Hel'),
            _chunk(content: ''),
            _chunk(content: 'lo', finishReason: 'stop'),
            _chunk(usage: _usage, withChoice: false),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionTextDelta('Hel'),
        CompletionTextDelta('lo'),
        CompletionUsageReported(promptTokens: 10, completionTokens: 5),
        CompletionFinished(CompletionStopReason.stop),
      ]);
    });

    test('reads how much of the completion went to reasoning', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(content: 'ok', finishReason: 'stop'),
            _chunk(
              usage: {
                ..._usage,
                'completion_tokens_details': {'reasoning_tokens': 3},
              },
              withChoice: false,
            ),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(
        events,
        contains(
          const CompletionUsageReported(
            promptTokens: 10,
            completionTokens: 5,
            reasoningTokens: 3,
          ),
        ),
      );
    });

    test('reads the charge a provider stamps on its usage', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(content: 'ok', finishReason: 'stop'),
            _chunk(usage: {..._usage, 'cost': 0.0125}, withChoice: false),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(
        events,
        contains(
          const CompletionUsageReported(
            promptTokens: 10,
            completionTokens: 5,
            cost: 0.0125,
          ),
        ),
      );
    });

    test('reassembles a charge split across wire chunks', () async {
      final body = _sse([
        _chunk(content: 'ok', finishReason: 'stop'),
        _chunk(usage: {..._usage, 'cost': 0.0125}, withChoice: false),
      ]);
      final cut = body.indexOf('"cost"') + 3;
      final client = clientFor(
        respond: (_) async => http.StreamedResponse(
          Stream.fromIterable([
            utf8.encode(body.substring(0, cut)),
            utf8.encode(body.substring(cut)),
          ]),
          200,
          headers: const {'content-type': 'text/event-stream'},
        ),
      );

      final events = await client.complete(request).toList();

      expect(
        events.whereType<CompletionUsageReported>().single.cost,
        0.0125,
      );
    });

    test('keeps each concurrent completion to its own charge', () async {
      var served = 0;
      final client = clientFor(
        respond: (_) async {
          final cost = ++served == 1 ? 0.1 : 0.2;
          await Future<void>.delayed(Duration(milliseconds: served * 5));
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(
                _sse([
                  _chunk(content: 'ok', finishReason: 'stop'),
                  _chunk(usage: {..._usage, 'cost': cost}, withChoice: false),
                ]),
              ),
            ),
            200,
            headers: const {'content-type': 'text/event-stream'},
          );
        },
      );

      final first = client.complete(request).toList();
      final second = client.complete(request).toList();
      final costs = [
        for (final events in await Future.wait([first, second]))
          events.whereType<CompletionUsageReported>().single.cost,
      ];

      expect(costs, [0.1, 0.2]);
    });

    test('sends the mapped request body and auth headers', () async {
      final client = clientFor(
        respond: streamBody(_sse([_chunk(content: 'ok')])),
        headers: const {'X-Title': 'bestie'},
      );
      const fullRequest = CompletionRequest(
        model: 'test/model',
        messages: [
          CompletionSystemMessage('be nice'),
          CompletionUserMessage('hi'),
          CompletionAssistantMessage(
            text: 'calling',
            reasoning: 'hmm',
            toolCalls: [
              CompletionToolCall(
                id: 'call_1',
                name: 'echo',
                rawArguments: '{"text":"hi"}',
              ),
            ],
          ),
          CompletionToolResultMessage(
            toolCallId: 'call_1',
            name: 'echo',
            content: 'hi',
          ),
          CompletionAssistantMessage(text: ''),
        ],
        tools: [
          CompletionTool(
            name: 'echo',
            description: 'Echoes',
            parameters: {'type': 'object'},
          ),
        ],
        sampling: CompletionSampling(
          temperature: 0.5,
          topP: 0.9,
          frequencyPenalty: 0.1,
          presencePenalty: 0.2,
          seed: 7,
          maxOutputTokens: 256,
        ),
        reasoning: CompletionReasoningEffort(CompletionEffort.max),
        stopSequences: ['END'],
      );

      await client.complete(fullRequest).drain<void>();

      final sent = requests.single;
      expect(sent.url, Uri.parse('https://example.test/v1/chat/completions'));
      expect(sent.headers['Authorization'], 'Bearer sk-test');
      expect(sent.headers['X-Title'], 'bestie');
      final body = jsonDecode(bodies.single) as Map<String, Object?>;
      expect(body['model'], 'test/model');
      expect(body['stream'], isTrue);
      expect(body['stream_options'], {'include_usage': true});
      expect(body['temperature'], 0.5);
      expect(body['top_p'], 0.9);
      expect(body['frequency_penalty'], 0.1);
      expect(body['presence_penalty'], 0.2);
      expect(body['seed'], 7);
      expect(body['max_completion_tokens'], 256);
      expect(body['stop'], ['END']);
      expect(body['reasoning_effort'], 'max');
      expect(body.containsKey('reasoning'), isFalse);
      expect(body['tools'], [
        {
          'type': 'function',
          'function': {
            'name': 'echo',
            'description': 'Echoes',
            'parameters': {'type': 'object'},
          },
        },
      ]);
      final messages = body['messages']! as List<Object?>;
      expect(messages[0], {'role': 'system', 'content': 'be nice'});
      expect(messages[1], {'role': 'user', 'content': 'hi'});
      final assistant = messages[2]! as Map<String, Object?>;
      expect(assistant['role'], 'assistant');
      expect(assistant['content'], 'calling');
      expect(assistant['tool_calls'], [
        {
          'id': 'call_1',
          'type': 'function',
          'function': {'name': 'echo', 'arguments': '{"text":"hi"}'},
        },
      ]);
      expect(assistant.containsKey('reasoning_details'), isFalse);
      expect(messages[3], {
        'role': 'tool',
        'tool_call_id': 'call_1',
        'content': 'hi',
      });
      final emptyAssistant = messages[4]! as Map<String, Object?>;
      expect(emptyAssistant.containsKey('content'), isFalse);
      expect(emptyAssistant.containsKey('tool_calls'), isFalse);
    });

    test('omits auth and reasoning when the request has neither', () async {
      final client = clientFor(
        respond: streamBody(_sse([_chunk(content: 'ok')])),
        apiKey: null,
      );

      await client.complete(request).drain<void>();

      expect(requests.single.headers.containsKey('Authorization'), isFalse);
      final body = jsonDecode(bodies.single) as Map<String, Object?>;
      expect(body.containsKey('reasoning_effort'), isFalse);
      expect(body.containsKey('reasoning'), isFalse);
      expect(body.containsKey('tools'), isFalse);
      expect(body.containsKey('stop'), isFalse);
    });

    test("adds the dialect's headers and body fields", () async {
      final dialect = MockOpenAiDialect();
      when(() => dialect.extensionsFor(any())).thenReturn(
        const OpenAiExtensions(
          headers: {'X-Agent': 'primary:1'},
          body: {
            'chat_template_kwargs': {'enable_thinking': true},
          },
        ),
      );
      final client = clientFor(
        respond: streamBody(_sse([_chunk(content: 'ok')])),
        headers: const {'X-Title': 'bestie'},
        dialect: dialect,
      );

      final primaryRequest = _requestFrom(_primary);
      await client.complete(primaryRequest).drain<void>();

      verify(() => dialect.extensionsFor(primaryRequest)).called(1);
      final sent = requests.single;
      expect(sent.headers['X-Agent'], 'primary:1');
      expect(sent.headers['X-Title'], 'bestie');
      final body = jsonDecode(bodies.single) as Map<String, Object?>;
      expect(body['chat_template_kwargs'], {'enable_thinking': true});
      expect(body['model'], 'test/model');
    });

    test('asks the dialect afresh for every completion', () async {
      final dialect = MockOpenAiDialect();
      when(() => dialect.extensionsFor(any())).thenAnswer((invocation) {
        final sent = invocation.positionalArguments.single as CompletionRequest;
        return OpenAiExtensions(headers: {'X-Agent': sent.agent!.id});
      });
      final client = clientFor(
        respond: streamBody(_sse([_chunk(content: 'ok')])),
        dialect: dialect,
      );

      await client.complete(_requestFrom(_helper)).drain<void>();
      await client.complete(_requestFrom(_primary)).drain<void>();

      expect(requests.map((sent) => sent.headers['X-Agent']), [
        'subagent:2',
        'primary:1',
      ]);
    });

    test('streams reasoning deltas from either reasoning field', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(reasoningContent: 'think '),
            _chunk(reasoning: 'more'),
            _chunk(reasoning: ''),
            _chunk(content: 'answer', finishReason: 'stop'),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionReasoningDelta('think '),
        CompletionReasoningDelta('more'),
        CompletionTextDelta('answer'),
        CompletionFinished(CompletionStopReason.stop),
      ]);
    });

    test('emits complete tool calls after accumulating fragments', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(
              toolCalls: [
                {
                  'index': 0,
                  'id': 'call_a',
                  'type': 'function',
                  'function': {'name': 'echo', 'arguments': '{"te'},
                },
                {
                  'index': 1,
                  'id': 'call_b',
                  'type': 'function',
                  'function': {'name': 'sum', 'arguments': '{"values":[1,'},
                },
              ],
            ),
            _chunk(
              toolCalls: [
                {
                  'index': 0,
                  'function': {'arguments': 'xt":"hi"}'},
                },
                {
                  'index': 1,
                  'function': {'arguments': '2]}'},
                },
              ],
            ),
            _chunk(finishReason: 'tool_calls'),
            _chunk(usage: _usage, withChoice: false),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionToolCallStarted(name: 'echo'),
        CompletionToolCallStarted(name: 'sum'),
        CompletionToolCallEmitted(
          CompletionToolCall(
            id: 'call_a',
            name: 'echo',
            rawArguments: '{"text":"hi"}',
          ),
        ),
        CompletionToolCallEmitted(
          CompletionToolCall(
            id: 'call_b',
            name: 'sum',
            rawArguments: '{"values":[1,2]}',
          ),
        ),
        CompletionUsageReported(promptTokens: 10, completionTokens: 5),
        CompletionFinished(CompletionStopReason.toolCalls),
      ]);
      final emitted = events[2] as CompletionToolCallEmitted;
      expect(emitted.call.arguments, {'text': 'hi'});
      final listArguments = events[3] as CompletionToolCallEmitted;
      expect(listArguments.call.arguments, {
        'values': [1, 2],
      });
    });

    test('announces a tool call once its name is known', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(
              toolCalls: [
                {'index': 0, 'id': 'call_a', 'type': 'function'},
              ],
            ),
            _chunk(content: 'note'),
            _chunk(
              toolCalls: [
                {
                  'index': 0,
                  'function': {'name': 'echo', 'arguments': '{}'},
                },
              ],
            ),
            _chunk(
              toolCalls: [
                {
                  'index': 0,
                  'function': {'arguments': ''},
                },
              ],
            ),
            _chunk(finishReason: 'tool_calls'),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionTextDelta('note'),
        CompletionToolCallStarted(name: 'echo'),
        CompletionToolCallEmitted(
          CompletionToolCall(
            id: 'call_a',
            name: 'echo',
            rawArguments: '{}',
          ),
        ),
        CompletionFinished(CompletionStopReason.toolCalls),
      ]);
    });

    const first = {
      'index': 0,
      'id': 'call_a',
      'type': 'function',
      'function': {'name': 'echo', 'arguments': '{}'},
    };

    test(
      'announces parallel calls in index order when names arrive late',
      () async {
        final client = clientFor(
          respond: streamBody(
            _sse([
              _chunk(
                toolCalls: [
                  {'index': 0, 'id': 'zero'},
                  {...first, 'index': 1},
                ],
              ),
              _chunk(
                toolCalls: [
                  {
                    'index': 0,
                    'function': {'name': 'read', 'arguments': '{}'},
                  },
                ],
                finishReason: 'tool_calls',
              ),
            ]),
          ),
        );
        final events = await client.complete(request).toList();
        expect(
          events.whereType<CompletionToolCallStarted>().map((e) => e.name),
          ['read', 'echo'],
        );
        expect(
          events.whereType<CompletionToolCallEmitted>().map((e) => e.call.id),
          ['zero', 'call_a'],
        );
      },
    );

    test(
      'reports bad wire evidence without emitting a valid sibling',
      () async {
        for (final raw in ['{"text":', '[]', 'null', '', '42']) {
          final client = clientFor(
            respond: streamBody(
              _sse([
                _chunk(toolCalls: [first]),
                _chunk(
                  toolCalls: [
                    {
                      'index': 1,
                      'id': 'call_b',
                      'function': {'name': 'echo', 'arguments': raw},
                    },
                  ],
                ),
                _chunk(finishReason: 'tool_calls'),
              ]),
            ),
          );
          final events = await client.complete(request).toList();
          expect(events.whereType<CompletionToolCallEmitted>(), isEmpty);
          final failure = (events.last as CompletionFailed).failure;
          expect(failure.kind, CompletionFailureKind.malformedResponse);
          expect(failure.invalidCall!.rawArguments, raw);
        }
      },
    );

    test(
      'a malformed SSE frame prevents dispatch of its complete prefix',
      () async {
        final prefix = _sse([
          _chunk(toolCalls: [first]),
        ], done: false);
        final finish = _sse([_chunk(finishReason: 'tool_calls')]);
        final client = clientFor(
          respond: streamBody('${prefix}data: {"choices": [\n\n$finish'),
        );
        final events = await client.complete(request).toList();
        expect(events.whereType<CompletionToolCallEmitted>(), isEmpty);
        expect(
          (events.last as CompletionFailed).failure.kind,
          CompletionFailureKind.malformedResponse,
        );
      },
    );

    test('refuses incomplete groups and ambiguous wire identities', () async {
      final call = _chunk(toolCalls: [first]);
      final done = _chunk(finishReason: 'tool_calls');
      for (final chunks in [
        [call],
        [done],
        [call, _chunk(finishReason: 'length')],
        [call, _chunk(finishReason: 'stop')],
        [call, done, call],
        [call, done, done],
        [
          call,
          {...done, 'id': 'different'},
        ],
        [
          call,
          _chunk(
            toolCalls: [
              {'index': 1},
            ],
          ),
          done,
        ],
        [
          call,
          _chunk(
            toolCalls: [
              {...first, 'index': 1},
            ],
          ),
          done,
        ],
        [
          call,
          _chunk(
            toolCalls: [
              {...first, 'index': 2},
            ],
          ),
          done,
        ],
        [
          call,
          _chunk(
            toolCalls: [
              {'index': 0, 'id': 'other'},
            ],
          ),
          done,
        ],
        [
          call,
          _chunk(
            toolCalls: [
              {
                'index': 0,
                'function': {'name': 'other'},
              },
            ],
          ),
          done,
        ],
        [
          _chunk(
            toolCalls: [
              {...first}..remove('index'),
            ],
          ),
          done,
        ],
        [
          _chunk(
            toolCalls: [
              {...first}..remove('id'),
            ],
          ),
          done,
        ],
      ]) {
        final client = clientFor(respond: streamBody(_sse(chunks)));
        final events = await client.complete(request).toList();
        expect(events.whereType<CompletionToolCallEmitted>(), isEmpty);
        expect(events.last, isA<CompletionFailed>(), reason: '$chunks');
      }
    });

    test('reports how far the server has read the prompt', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(
              promptProgress: {
                'total': 100,
                'cache': 20,
                'processed': 60,
                'image_stage': 'encoding',
                'time_ms': 12,
              },
            ),
            _chunk(promptProgress: {'total': 100, 'processed': 'lots'}),
            _chunk(promptProgress: {'total': 10, 'processed': 5}),
            _chunk(content: 'ok', finishReason: 'stop'),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionPrefillProgressed(
          total: 80,
          processed: 40,
          imageStage: ImageStage.encoding,
        ),
        CompletionPrefillProgressed(total: 10, processed: 5),
        CompletionTextDelta('ok'),
        CompletionFinished(CompletionStopReason.stop),
      ]);
    });

    test('credits counted tokens to the deltas they decoded into', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(predicted: 0),
            _chunk(reasoningContent: 'hm', predicted: 2),
            _chunk(predicted: 3),
            _chunk(reasoningContent: 'm', content: 'Hi', predicted: 5),
            _chunk(
              toolCalls: [
                {
                  'index': 0,
                  'id': 'call_a',
                  'function': {'name': 'echo', 'arguments': '{'},
                },
              ],
              predicted: 7,
            ),
            _chunk(
              toolCalls: [
                {
                  'index': 0,
                  'function': {'arguments': '}'},
                },
              ],
              predicted: 8,
            ),
            _chunk(finishReason: 'tool_calls', predicted: 9),
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionReasoningDelta('hm', tokens: 2),
        CompletionReasoningDelta('m', tokens: 3),
        CompletionTextDelta('Hi', tokens: 0),
        CompletionToolCallStarted(name: 'echo'),
        CompletionToolCallEmitted(
          CompletionToolCall(
            id: 'call_a',
            name: 'echo',
            rawArguments: '{}',
          ),
          tokens: 3,
        ),
        CompletionFinished(CompletionStopReason.toolCalls),
      ]);
    });

    test('maps the remaining finish reasons', () async {
      const reasons = {
        'length': CompletionStopReason.length,
        'content_filter': CompletionStopReason.contentFilter,
        'mystery': CompletionStopReason.other,
      };
      for (final entry in reasons.entries) {
        final client = clientFor(
          respond: streamBody(
            _sse([_chunk(content: 'x', finishReason: entry.key)]),
          ),
        );
        final events = await client.complete(request).toList();
        expect(events.last, CompletionFinished(entry.value));
      }
    });

    test('rejects a stream without a finish reason', () async {
      final client = clientFor(
        respond: streamBody(_sse([_chunk(content: 'x')], done: false)),
      );

      final events = await client.complete(request).toList();

      expect(events.first, const CompletionTextDelta('x'));
      expect(
        (events.last as CompletionFailed).failure.kind,
        CompletionFailureKind.malformedResponse,
      );
    });

    test('passes structured HTTP refusals to the server dialect', () async {
      final dialect = _ErrorDialect();
      when(
        () => dialect.extensionsFor(request),
      ).thenReturn(const OpenAiExtensions());
      const measured = CompletionFailure(
        kind: CompletionFailureKind.badRequest,
        message: 'full',
        promptTokens: 81,
        effectiveLimit: 100,
      );
      when(() => dialect.decodeError(any(), 'full')).thenAnswer((call) {
        final body = call.positionalArguments.first as Map<String, Object?>;
        expect(body['count'], 81);
        return measured;
      });
      final client = clientFor(
        dialect: dialect,
        respond: streamBody(
          jsonEncode({
            'error': {'message': 'full', 'code': 'context_length_exceeded'},
            'count': 81,
          }),
          status: 400,
        ),
      );
      expect(await client.complete(request).toList(), [
        const CompletionFailed(measured),
      ]);
    });

    test(
      'identifies only structured context rejections before generation',
      () async {
        final client = clientFor(
          respond: streamBody(
            jsonEncode({
              'error': {'message': 'full', 'code': 'context_length_exceeded'},
            }),
            status: 400,
          ),
        );
        final event = await client.complete(request).single as CompletionFailed;
        expect(event.failure.kind, CompletionFailureKind.contextLengthExceeded);
        expect(event.failure.message, 'full');
        expect(event.failure.promptTokens, isNull);
      },
    );

    test('maps HTTP failures to failure kinds', () async {
      const cases = {
        401: CompletionFailureKind.auth,
        403: CompletionFailureKind.auth,
        429: CompletionFailureKind.rateLimit,
        400: CompletionFailureKind.badRequest,
        404: CompletionFailureKind.badRequest,
        500: CompletionFailureKind.server,
        503: CompletionFailureKind.server,
      };
      for (final entry in cases.entries) {
        final client = clientFor(
          respond: streamBody(
            jsonEncode({
              'error': {'message': 'nope ${entry.key}', 'type': 'err'},
            }),
            status: entry.key,
          ),
        );

        final events = await client.complete(request).toList();

        expect(events, [
          CompletionFailed(
            CompletionFailure(kind: entry.value, message: 'nope ${entry.key}'),
          ),
        ]);
      }
    });

    test('maps non-JSON HTTP failures by status code', () async {
      const cases = {
        418: CompletionFailureKind.badRequest,
        502: CompletionFailureKind.server,
      };
      for (final entry in cases.entries) {
        final client = clientFor(
          respond: streamBody('plain text failure', status: entry.key),
        );

        final events = await client.complete(request).toList();

        expect(events, [
          CompletionFailed(
            CompletionFailure(
              kind: entry.value,
              message: 'plain text failure',
            ),
          ),
        ]);
      }
    });

    test('reports inline stream errors as server failures', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            _chunk(content: 'partial'),
            {
              'error': {'message': 'provider exploded', 'code': 502},
            },
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionTextDelta('partial'),
        CompletionFailed(
          CompletionFailure(
            kind: CompletionFailureKind.server,
            message: 'provider exploded',
          ),
        ),
      ]);
    });

    test('a non-JSON error frame still terminates the stream', () async {
      final client = clientFor(
        respond: streamBody('event: error\ndata: plain text failure\n\n'),
      );
      final event = await client.complete(request).single;
      expect(
        (event as CompletionFailed).failure.kind,
        CompletionFailureKind.server,
      );
    });

    test('reports unparseable chunks as malformed responses', () async {
      final client = clientFor(
        respond: streamBody(
          _sse([
            {
              'choices': [
                {
                  'delta': {'content': 42},
                },
              ],
            },
          ]),
        ),
      );

      final events = await client.complete(request).toList();

      expect(events, hasLength(1));
      final failed = events.single as CompletionFailed;
      expect(failed.failure.kind, CompletionFailureKind.malformedResponse);
    });

    test('reports transport errors as network failures', () async {
      final client = clientFor(
        respond: (_) => throw http.ClientException('socket closed'),
      );

      final events = await client.complete(request).toList();

      expect(events, const [
        CompletionFailed(
          CompletionFailure(
            kind: CompletionFailureKind.network,
            message: 'socket closed',
          ),
        ),
      ]);
    });

    test('reports anything else as a malformed response', () async {
      final client = clientFor(respond: (_) => throw StateError('odd'));

      final events = await client.complete(request).toList();

      expect(events, hasLength(1));
      final failed = events.single as CompletionFailed;
      expect(failed.failure.kind, CompletionFailureKind.malformedResponse);
      expect(failed.failure.message, contains('odd'));
    });

    test(
      'an abort after prefill cannot be reported as a successful stop',
      () async {
        final cancellation = CancellationTokenSource();
        final client = OpenAiCompletionClient(
          baseUrl: baseUrl,
          clientFactory: () => MockClient(
            (_) async => http.Response(
              _sse([
                _chunk(promptProgress: {'processed': 1, 'total': 10}),
                _chunk(content: 'late'),
              ]),
              200,
            ),
          ),
        );
        final events = await client
            .complete(request, cancellationToken: cancellation.token)
            .map((event) {
              if (event is CompletionPrefillProgressed) cancellation.cancel();
              return event;
            })
            .toList();
        expect(events.first, isA<CompletionPrefillProgressed>());
        expect(
          (events.last as CompletionFailed).failure.kind,
          CompletionFailureKind.cancelled,
        );
        expect(events.whereType<CompletionFinished>(), isEmpty);
      },
    );

    test('a cancelled token prevents opening a connection', () async {
      final cancellation = CancellationTokenSource()..cancel();
      final client = OpenAiCompletionClient(
        baseUrl: baseUrl,
        clientFactory: () => fail('Opened a connection after cancellation'),
      );
      final result = await client
          .complete(request, cancellationToken: cancellation.token)
          .single;
      expect(
        (result as CompletionFailed).failure.kind,
        CompletionFailureKind.cancelled,
      );
    });

    test('reports an abort during the request as cancelled', () async {
      final httpClient = MockHttpClient();
      final closed = Completer<void>();
      when(httpClient.close).thenAnswer((_) {
        if (!closed.isCompleted) {
          closed.completeError(http.ClientException('closed'));
        }
      });
      when(() => httpClient.send(any())).thenAnswer((_) async {
        await closed.future;
        throw StateError('unreachable');
      });
      final client = OpenAiCompletionClient(
        baseUrl: baseUrl,
        clientFactory: () => httpClient,
      );
      final cancellation = CancellationTokenSource();

      final events = client
          .complete(request, cancellationToken: cancellation.token)
          .toList();
      await Future<void>.delayed(Duration.zero);
      cancellation.cancel();

      final collected = await events;
      expect(collected, hasLength(1));
      final failed = collected.single as CompletionFailed;
      expect(failed.failure.kind, CompletionFailureKind.cancelled);
    });
  });
}
