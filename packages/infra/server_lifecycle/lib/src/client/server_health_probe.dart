import 'package:http/http.dart' as http;
import 'package:server_lifecycle/src/client/loopback.dart';
import 'package:server_lifecycle/src/models/health_response.dart';

/// Asks a server for its handshake.
final class ServerHealthProbe {
  ServerHealthProbe({
    required http.Client client,
    required String healthPath,
    required Duration timeout,
  }) : _client = client,
       _healthPath = healthPath,
       _timeout = timeout;

  final http.Client _client;
  final String _healthPath;
  final Duration _timeout;

  /// The handshake, or null when nothing answers on [port] in time.
  Future<HealthResponse?> health(int port) async {
    try {
      final response = await _client
          .get(loopbackUri(port, _healthPath))
          .timeout(_timeout);
      if (response.statusCode != 200) return null;
      return HealthResponseMapper.fromJson(response.body);
    } on Object {
      return null;
    }
  }
}
