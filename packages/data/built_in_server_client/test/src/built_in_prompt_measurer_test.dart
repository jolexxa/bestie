import 'dart:async';
import 'dart:convert';

import 'package:built_in_server_client/src/bestie_server_dialect.dart';
import 'package:built_in_server_client/src/built_in_prompt_measurer.dart';
import 'package:built_in_server_client/src/models/built_in_server_connection.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockClient extends Mock implements http.Client {}

const _request = CompletionRequest(
  model: 'qwen',
  agent: AgentIdentity(id: 'p', kind: AgentIdentityKind.primary),
  messages: [CompletionUserMessage('hi')],
  tools: [
    CompletionTool(
      name: 'lookup',
      description: 'Look up a word',
      parameters: {'type': 'object'},
    ),
  ],
  reasoning: CompletionReasoningDisabled(),
  sampling: CompletionSampling(temperature: 0.4, maxOutputTokens: 32),
  compactionRatio: 0.75,
);

void main() {
  const timeout = Duration(seconds: 2);
  final body = jsonEncode({
    bestiePromptTokensField: 120,
    bestieEffectiveLimitField: 100,
  });
  final dialect = BestieServerDialect();
  BuiltInPromptMeasurer measurer(http.Client Function() factory) =>
      BuiltInPromptMeasurer(
        endpoint: MeasurementEndpoint(
          const BuiltInServerAttached(ownerToken: 'secret', port: 8080, pid: 1),
        ),
        dialect: dialect,
        clientFactory: factory,
        timeout: timeout,
      );

  setUpAll(() => registerFallbackValue(http.Request('POST', Uri())));

  test(
    'counts the same text, tools, and template inputs as generation',
    () async {
      final sent = <http.Request>[];
      http.Client factory() => MockClient((post) async {
        sent.add(post);
        return http.Response(
          body,
          post.url.path == bestieMeasurePath ? 200 : 400,
        );
      });
      final count =
          await measurer(
                factory,
              ).measure(_request, cancellationToken: CancellationToken.none)
              as ExactTokenCount;
      expect(count.tokens, 120);
      expect(count.effectiveLimit, 100);
      final post = sent.single;
      expect(post.method, 'POST');
      expect(post.url, Uri.parse('http://127.0.0.1:8080/bestie/v1/measure'));
      expect(post.headers[bestieOwnerHeader], 'secret');
      expect(post.headers[bestieAgentHeader], 'p');
      expect(post.followRedirects, isFalse);
      final client = OpenAiCompletionClient(
        baseUrl: Uri.parse('http://127.0.0.1:8080/v1'),
        dialect: dialect,
        clientFactory: factory,
      );
      await client.complete(_request).drain<void>();
      expect(sent.last.url.path, '/v1/chat/completions');
      expect(jsonDecode(post.body), jsonDecode(sent.last.body));
    },
  );

  test(
    'malformed counts and transient errors leave measurement retryable',
    () async {
      final replies = [
        http.Response('not json', 200),
        http.Response('{}', 200),
        http.Response(
          '{"bestie_prompt_tokens":-1,"bestie_effective_limit":2}',
          200,
        ),
        http.Response(
          '{"bestie_prompt_tokens":1,"bestie_effective_limit":-2}',
          200,
        ),
        http.Response(
          '{"bestie_prompt_tokens":1.2,"bestie_effective_limit":2}',
          200,
        ),
        http.Response(body, 503),
        http.Response('{"error":{"code":"agent_not_found"}}', 404),
        http.Response('{"error":{"code":"model_not_found"}}', 404),
        http.Response(body, 200),
      ];
      var index = 0;
      final counter = measurer(() => MockClient((_) async => replies[index++]));
      for (var i = 0; i < replies.length - 1; i++) {
        expect(
          await counter.measure(
            _request,
            cancellationToken: CancellationToken.none,
          ),
          isA<MeasurementUnavailable>(),
        );
      }
      expect(
        await counter.measure(
          _request,
          cancellationToken: CancellationToken.none,
        ),
        isA<ExactTokenCount>(),
      );
    },
  );

  test('pre-cancelled work never creates a client', () async {
    final source = CancellationTokenSource()..cancel();
    var opened = false;
    final counter = measurer(() {
      opened = true;
      return _MockClient();
    });
    expect(
      await counter.measure(_request, cancellationToken: source.token),
      isA<MeasurementUnavailable>(),
    );
    expect(opened, isFalse);
  });

  for (final reason in ['cancel', 'timeout', 'transport error']) {
    test('$reason releases the request and leaves the next attempt usable', () {
      fakeAsync((time) {
        final wire = _MockClient();
        final pending = Completer<http.StreamedResponse>();
        when(() => wire.send(any())).thenAnswer((_) => pending.future);
        final source = CancellationTokenSource();
        var opened = 0;
        final counter = measurer(
          () => opened++ == 0
              ? wire
              : MockClient((_) async => http.Response(body, 200)),
        );
        PromptMeasurement? result;
        unawaited(
          counter
              .measure(_request, cancellationToken: source.token)
              .then((value) => result = value),
        );
        time.flushMicrotasks();
        final request =
            verify(() => wire.send(captureAny())).captured.single
                as http.AbortableRequest;
        var aborted = false;
        unawaited(request.abortTrigger!.then((_) => aborted = true));
        switch (reason) {
          case 'cancel':
            source.cancel();
          case 'timeout':
            time.elapse(timeout);
          case 'transport error':
            pending.completeError(http.ClientException('connection lost'));
        }
        time.flushMicrotasks();
        expect(result, isA<MeasurementUnavailable>());
        verify(wire.close).called(1);
        if (reason != 'transport error') expect(aborted, isTrue);
        expect(time.nonPeriodicTimerCount, 0);
        unawaited(
          counter
              .measure(_request, cancellationToken: CancellationToken.none)
              .then((value) => result = value),
        );
        time.flushMicrotasks();
        expect(result, isA<ExactTokenCount>());
      });
    });
  }
}
