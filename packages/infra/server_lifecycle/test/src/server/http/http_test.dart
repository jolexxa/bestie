import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late StreamController<HttpRequest> requests;
  late HttpClient client;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = StreamController<HttpRequest>();
    server.listen(requests.add);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await requests.close();
  });

  Future<HttpClientResponse> get() async =>
      (await client.get('127.0.0.1', server.port, '/')).close();

  Future<HttpRequest> nextRequest() => requests.stream.first;

  group('JSON replies', () {
    Future<HttpClientResponse> answeredWith(
      Future<void> Function(HttpRequest request) reply,
    ) async {
      final response = get();
      await reply(await nextRequest());
      return response;
    }

    test('replyJson encodes the body', () async {
      final response = await answeredWith(
        (request) => replyJson(request, {'ok': true}, status: 201),
      );

      expect(response.statusCode, 201);
      expect(response.headers.contentType?.mimeType, 'application/json');
      expect(await utf8.decodeStream(response), '{"ok":true}');
    });

    test('replyEncoded sends a body already encoded', () async {
      final response = await answeredWith(
        (request) => replyEncoded(request, '{"a":1}'),
      );

      expect(response.statusCode, 200);
      expect(await utf8.decodeStream(response), '{"a":1}');
    });

    test('replyError sends an OpenAI-style error', () async {
      final response = await answeredWith(
        (request) => replyError(
          request,
          status: 404,
          code: 'model_not_found',
          message: 'No such model.',
        ),
      );

      expect(response.statusCode, 404);
      expect(jsonDecode(await utf8.decodeStream(response)), {
        'error': {
          'message': 'No such model.',
          'type': 'invalid_request_error',
          'code': 'model_not_found',
        },
      });
    });
  });

  group('ClientConnection', () {
    test('replies with a status, a JSON body, and a close', () async {
      final response = get();
      final connection = await ClientConnection.take(await nextRequest());

      await connection.reply('{"x":1}', status: HttpStatus.conflict);
      final answer = await response;

      expect(answer.statusCode, HttpStatus.conflict);
      expect(answer.reasonPhrase, 'Conflict');
      expect(answer.headers.value(HttpHeaders.connectionHeader), 'close');
      expect(answer.headers.contentLength, 7);
      expect(await utf8.decodeStream(answer), '{"x":1}');
      await expectLater(connection.closed, completes);
    });

    test('names a status it has no phrase for generically', () async {
      final response = get();
      final connection = await ClientConnection.take(await nextRequest());

      await connection.reply('{}', status: HttpStatus.paymentRequired);

      expect((await response).reasonPhrase, 'Status');
    });

    test('streams server-sent events and ends with [DONE]', () async {
      final response = get();
      final connection = await ClientConnection.take(await nextRequest())
        ..startEvents()
        ..send({'n': 1})
        ..send({'n': 2});

      await connection.finish();
      final answer = await response;
      connection.send({'n': 3});

      expect(answer.headers.contentType?.mimeType, 'text/event-stream');
      expect(answer.headers.value(HttpHeaders.cacheControlHeader), 'no-cache');
      expect(
        await utf8.decodeStream(answer),
        'data: {"n":1}\n\ndata: {"n":2}\n\ndata: [DONE]\n\n',
      );
    });

    test('learns the moment the client hangs up', () async {
      final socket = await Socket.connect('127.0.0.1', server.port);
      socket.write('GET / HTTP/1.1\r\nHost: localhost\r\n\r\n');
      final connection = await ClientConnection.take(await nextRequest());
      var closed = false;
      unawaited(connection.closed.then((_) => closed = true));

      socket.destroy();
      await connection.closed;
      await connection.end();

      expect(closed, isTrue);
    });
  });
}
