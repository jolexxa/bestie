import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'provider.dart';

/// The PTY child reaches this fixture through its ordinary custom provider.
final class ScriptedEndpoint implements TestProvider {
  @override
  String get tag => 'scripted';
  @override
  String get displayName => 'Test Endpoint';

  final prompts = <String>[];

  @override
  Future<Map<String, Object>> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen(_serve);
    return {
      'provider': {
        'model': 'fixture:scripted',
        'endpoints': {
          'fixture': {
            'displayName': displayName,
            'baseUrl': 'http://127.0.0.1:${server.port}/v1',
          },
        },
      },
    };
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    switch (request.uri.path) {
      case '/v1/models':
        response
          ..headers.contentType = ContentType.json
          ..write('{"data":[{"id":"scripted"}]}');
      case '/v1/chat/completions':
        final body = await utf8.decoder.bind(request).join();
        final payload = jsonDecode(body) as Map<String, Object?>;
        prompts.add(jsonEncode(payload['messages']));
        response.headers.contentType = ContentType('text', 'event-stream');
        response
          ..write(
            _event({'role': 'assistant', 'content': 'reply-${prompts.length}'}),
          )
          ..write(_event({}, finish: 'stop'))
          ..write('data: [DONE]\n\n');
      default:
        response.statusCode = HttpStatus.notFound;
        fail('Unexpected endpoint ${request.uri.path}');
    }
    await response.close();
  }

  String _event(Map<String, String> delta, {String? finish}) {
    final chunk = jsonEncode({
      'choices': [
        {'index': 0, 'delta': delta, 'finish_reason': finish},
      ],
    });
    return 'data: $chunk\n\n';
  }
}
