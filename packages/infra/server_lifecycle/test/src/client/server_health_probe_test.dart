import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

void main() {
  final requests = <http.Request>[];

  ServerHealthProbe probeAnswering(
    FutureOr<http.Response> Function(http.Request request) answer, {
    Duration timeout = const Duration(seconds: 5),
  }) => ServerHealthProbe(
    client: MockClient((request) async {
      requests.add(request);
      return answer(request);
    }),
    healthPath: '/v1/health',
    timeout: timeout,
  );

  setUp(requests.clear);

  test('addresses servers on loopback', () {
    expect(loopbackUri(4100, '/v1'), Uri.parse('http://127.0.0.1:4100/v1'));
  });

  test('reads the handshake from the health path', () async {
    final probe = probeAnswering(
      (_) => http.Response(
        const HealthResponse(
          protocolVersion: 1,
          serverVersion: '0.1.0',
          pid: 7,
        ).toJson(),
        200,
      ),
    );

    final health = await probe.health(4100);

    expect(health?.pid, 7);
    expect(requests.single.url, Uri.parse('http://127.0.0.1:4100/v1/health'));
  });

  test('is null when the server answers with an error', () async {
    final probe = probeAnswering((_) => http.Response('', 500));

    expect(await probe.health(4100), isNull);
  });

  test('is null when nothing answers', () async {
    final probe = probeAnswering(
      (_) => throw http.ClientException('refused'),
    );

    expect(await probe.health(4100), isNull);
  });

  test('is null when the server stalls past the timeout', () async {
    final probe = probeAnswering(
      (_) => Completer<http.Response>().future,
      timeout: const Duration(milliseconds: 10),
    );

    expect(await probe.health(4100), isNull);
  });
}
