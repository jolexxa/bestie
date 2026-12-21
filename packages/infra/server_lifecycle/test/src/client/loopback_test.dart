import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

void main() {
  test('the default client refuses a remote target before dialing', () async {
    final client = LoopbackClient();
    addTearDown(client.close);
    await expectLater(
      client.get(Uri.parse('https://external.test/')),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('refuses redirects and never contacts an external address', () async {
    final seen = <Uri>[];
    final client = LoopbackClient(
      inner: MockClient((request) async {
        seen.add(request.url);
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          307,
          headers: {'location': 'https://external.test/'},
        );
      }),
    );
    addTearDown(client.close);
    final local = loopbackUri(9090, '/v1/chat/completions');
    for (final uri in [
      local,
      Uri.parse('http://external.test/'),
      Uri.parse('http://user@127.0.0.1:9090/'),
    ]) {
      await expectLater(
        client.post(uri, body: 'private'),
        throwsA(isA<http.ClientException>()),
      );
    }
    expect(seen, [local]);
  });
  test('passes a local reply through unchanged', () async {
    final client = LoopbackClient(
      inner: MockClient((_) async => http.Response('ok', 200)),
    );
    addTearDown(client.close);
    expect((await client.get(loopbackUri(9090, '/'))).body, 'ok');
  });
}
