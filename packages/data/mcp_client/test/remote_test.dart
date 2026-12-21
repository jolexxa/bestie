import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mcp_client/mcp_client.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Http extends Mock implements http.Client {}

void main() {
  const url = 'https://host/mcp';
  const headers = {'Authorization': 'secret'};
  late _Http httpClient;
  late BestieMcpClient client;

  setUpAll(() => registerFallbackValue(http.Request('GET', Uri.parse(url))));
  setUp(() {
    httpClient = _Http();
    client = http.runWithClient(
      () => BestieMcpClient.forServer(
        McpServer('notes', McpHttp(url, headers)),
        cwd: '/',
        version: '1',
        environment: const {},
      ),
      () => httpClient,
    );
    addTearDown(client.close);
  });

  test('rejects malformed endpoints and transport header overrides', () {
    for (final uri in [
      'file:///a',
      'http://host',
      'https://me@host',
      'https://host:88888',
      'https://host#x',
      'https://host/a b',
    ]) {
      expect(McpHttp(uri, headers).valid, isFalse, reason: uri);
    }
    expect(McpHttp('http://127.0.0.1:9000', headers).valid, isTrue);
    for (final map in [
      {'X': 'a', 'x': 'b'},
      {'Mcp-Session-Id': 'a'},
      {'Host': 'a'},
      {'Bad key': 'a'},
      {'X': '\n'},
    ]) {
      expect(McpHttp(url, map).valid, isFalse);
    }
  });

  http.StreamedResponse response(
    int code, [
    String body = '',
    String type = 'application/json',
  ]) => http.StreamedResponse(
    Stream.value(utf8.encode(body)),
    code,
    headers: {
      'content-type': type,
      if (code == 200) 'mcp-session-id': 'session',
    },
  );

  for (final foreign in [true, false]) {
    test(
      'legacy SSE checks endpoint and closes the stream (foreign $foreign)',
      () async {
        final legacy = http.runWithClient(
          () => BestieMcpClient.forServer(
            McpServer('notes', McpSse(url, headers)),
            cwd: '/',
            version: '1',
            environment: const {},
          ),
          () => httpClient,
        );
        addTearDown(legacy.close);
        final events = StreamController<List<int>>();
        final endpoint = foreign ? 'https://other/messages' : '/messages';
        events.add(utf8.encode('event: endpoint\ndata: $endpoint\n\n'));
        final methods = <String>[];
        when(() => httpClient.send(any())).thenAnswer((call) async {
          final request = call.positionalArguments.single as http.Request;
          expect(request.headers['Authorization'], 'secret');
          expect(request.followRedirects, isFalse);
          if (request.method == 'GET') {
            return http.StreamedResponse(
              events.stream,
              200,
              headers: {'content-type': 'text/event-stream'},
            );
          }
          expect(request.url.toString(), 'https://host/messages');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final method = body['method'] as String;
          methods.add(method);
          if (!body.containsKey('id') ||
              request.body.contains('"name":"pause"')) {
            return response(202);
          }
          final result = switch (method) {
            'initialize' => {
              'protocolVersion': '2025-11-25',
              'capabilities': {'tools': <String, Object>{}},
              'serverInfo': {'name': 'legacy', 'version': '1'},
            },
            'tools/list' => {
              'tools': [
                {
                  'name': 'list',
                  'inputSchema': {'type': 'object'},
                },
              ],
            },
            _ => {
              'content': [
                {'type': 'text', 'text': 'ok'},
              ],
            },
          };
          final data = jsonEncode({
            'jsonrpc': '2.0',
            'id': body['id'],
            'result': result,
          });
          events.add(utf8.encode('event: message\ndata: $data\n\n'));
          return response(202);
        });
        final result = await legacy.discover();
        if (foreign) {
          expect(result, isA<McpUnavailable>());
          expect(methods, isEmpty);
        } else {
          expect(result, isA<McpDiscovered>());
          final pause = legacy.invoke('pause', {});
          await pumpEventQueue();
          pause.cancel();
          await pause.result;
          expect(await legacy.invoke('list', {}).result, isA<McpSucceeded>());
          expect(methods.where((m) => m == 'tools/call'), hasLength(2));
        }
        await legacy.close();
        expect(events.hasListener, isFalse);
        await events.close();
        verify(httpClient.close).called(1);
      },
    );
  }

  for (final status in [401, 403, 307]) {
    test('never follows or exposes HTTP $status', () async {
      when(() => httpClient.send(any())).thenAnswer((call) async {
        final request = call.positionalArguments.single as http.BaseRequest;
        expect(request.followRedirects, isFalse);
        return response(status, 'secret');
      });
      final result = await client.discover() as McpUnavailable;
      expect(result.reason, isNot(contains('secret')));
      if (status != 307) expect(result.reason, contains('$status'));
      verify(() => httpClient.send(any())).called(1);
    });
  }

  test(
    'negotiates JSON, reads SSE pages and never repeats a lost call',
    () async {
      var calls = 0;
      var deleted = false;
      final seen = <http.BaseRequest>[];
      when(() => httpClient.send(any())).thenAnswer((invocation) async {
        final request = invocation.positionalArguments.single as http.Request;
        seen.add(request);

        if (request.method == 'GET') return response(405);
        if (request.method == 'DELETE') {
          deleted = true;
          return response(204);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        String reply(Object result) =>
            jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result});
        switch (body['method']) {
          case 'initialize':
            return response(
              200,
              reply({
                'protocolVersion': '2025-11-25',
                'capabilities': {'tools': <String, Object>{}},
                'serverInfo': {'name': 'notes', 'version': '1'},
              }),
            );
          case 'tools/list':
            final next = (body['params'] as Map?)?['cursor'] == 'next';
            final data = reply({
              if (!next) 'nextCursor': 'next',
              'tools': [
                {
                  'name': next ? 'rename' : 'list',
                  'inputSchema': {'type': 'object'},
                },
              ],
            });
            return response(
              200,
              'event: message\ndata: $data\n\n',
              'text/event-stream',
            );
          case 'tools/call':
            if (request.body.contains('"name":"pause"')) return response(202);
            if (++calls == 1) throw http.ClientException('lost secret');
            return response(
              200,
              reply({
                'isError': true,
                'content': [
                  {'type': 'text', 'text': 'missing secret'},
                ],
              }),
            );
          default:
            return response(202);
        }
      });
      final tools = await client.discover();
      expect(tools, isA<McpDiscovered>());
      expect((tools as McpDiscovered).tools.map((t) => t.name), [
        'list',
        'rename',
      ]);
      expect(
        await client.invoke('rename', {}).result,
        isA<McpOutcomeUnknown>(),
      );
      expect(calls, 1);
      final pending = client.invoke('pause', {});
      await pumpEventQueue();
      pending.cancel();
      expect(await pending.result, isA<McpOutcomeUnknown>());
      final failure = await client.invoke('list', {}).result as McpFailed;
      expect(failure.message, isNot(contains('secret')));
      await client.close();
      expect(deleted, isTrue);
      expect(seen.first.headers['Mcp-Method'], 'server/discover');
      for (final request in seen) {
        expect(request.headers['Authorization'], 'secret');
        expect(request.followRedirects, isFalse);
        if (request != seen.first && request != seen[1]) {
          expect(
            request.headers['Mcp-Session-Id'],
            'session',
            reason: request.toString(),
          );
          expect(request.headers['MCP-Protocol-Version'], '2025-11-25');
        }
      }
      verify(httpClient.close).called(1);
    },
  );
}
