import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Where a server on this machine answers [path].
Uri loopbackUri(int port, String path) =>
    Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path);

/// Private server traffic stays on loopback even with an environment proxy.
final class LoopbackClient extends http.BaseClient {
  LoopbackClient({http.Client? inner})
    : _inner = inner ?? IOClient(HttpClient()..findProxy = null);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    if (uri.scheme != 'http' ||
        uri.host != '127.0.0.1' ||
        uri.userInfo.isNotEmpty) {
      throw http.ClientException('Expected a local server address.');
    }
    request.followRedirects = false;
    final response = await _inner.send(request);
    if (response.statusCode >= 300 && response.statusCode < 400) {
      await response.stream.listen(null).cancel();
      throw http.ClientException('The local server attempted a redirect.');
    }
    return response;
  }

  @override
  void close() => _inner.close();
}
