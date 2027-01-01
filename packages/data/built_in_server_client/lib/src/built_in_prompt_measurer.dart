import 'dart:async';
import 'dart:convert';

import 'package:built_in_server_client/src/bestie_server_dialect.dart';
import 'package:built_in_server_client/src/built_in_server_client.dart';
import 'package:built_in_server_client/src/models/built_in_server_connection.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:server_lifecycle/server_lifecycle.dart';

/// Route support belongs to the owner connection, across model changes.
@PartOf(BuiltInServerClient)
final class MeasurementEndpoint {
  MeasurementEndpoint(this._owner);

  final BuiltInServerAttached _owner;
  bool _unsupported = false;

  http.AbortableRequest _post(
    OpenAiExtensions extensions,
    Future<void> abort,
  ) =>
      http.AbortableRequest(
          'POST',
          loopbackUri(_owner.port, bestieMeasurePath),
          abortTrigger: abort,
        )
        ..followRedirects = false
        ..headers.addAll({
          'Content-Type': 'application/json',
          bestieOwnerHeader: _owner.ownerToken,
          ...extensions.headers,
        });

  PromptMeasurement _decode(http.Response response) {
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body case {
      'error': {'code': 'not_found'},
    } when response.statusCode == 404) {
      _unsupported = true;
    }
    if (body case {
      bestiePromptTokensField: final int count,
      bestieEffectiveLimitField: final int limit,
    } when response.statusCode == 200 && count >= 0 && limit >= 0) {
      return ExactTokenCount(count, effectiveLimit: limit);
    }
    return const MeasurementUnavailable();
  }
}

/// Measures one candidate with the loaded model's chat dialect. Each request
/// owns its transport so giving up on a count leaves generation available.
@PartOf(BuiltInServerClient)
final class BuiltInPromptMeasurer implements PromptMeasurer {
  BuiltInPromptMeasurer({
    required MeasurementEndpoint endpoint,
    required BestieServerDialect dialect,
    required http.Client Function() clientFactory,
    required Duration timeout,
  }) : _endpoint = endpoint,
       _dialect = dialect,
       _clientFactory = clientFactory,
       _timeout = timeout;

  final MeasurementEndpoint _endpoint;
  final BestieServerDialect _dialect;
  final http.Client Function() _clientFactory;
  final Duration _timeout;

  @override
  Future<PromptMeasurement> measure(
    CompletionRequest request, {
    required CancellationToken cancellationToken,
    LaunchPermit? permit,
  }) async {
    if (_endpoint._unsupported || cancellationToken.isCancellationRequested) {
      return const MeasurementUnavailable();
    }
    final deadline = CancellationTokenSource();
    final timer = Timer(_timeout, deadline.cancel);
    final abort = Future.any([
      cancellationToken.cancelled,
      deadline.token.cancelled,
    ]);
    http.Client? client;
    try {
      final extensions = _dialect.extensionsFor(request);
      final post = _endpoint._post(extensions, abort);
      if (request.hasImages) {
        final result = await Future.any([
          OpenAiChatBody.images(_dialect, request, extensions),
          abort.then<OpenAiImageResult?>((_) => null),
        ]);
        if (result is! OpenAiImageBody) return const MeasurementUnavailable();
        post.bodyBytes = result.bytes;
      } else {
        post.bodyBytes = utf8.encode(
          jsonEncode(OpenAiChatBody.text(request, extensions)),
        );
      }
      client = _clientFactory();
      if (cancellationToken.isCancellationRequested ||
          deadline.token.isCancellationRequested ||
          !(permit?.consume() ?? true)) {
        return const MeasurementUnavailable();
      }
      final response = await Future.any([
        client.send(post).then(http.Response.fromStream),
        abort.then<http.Response?>((_) => null),
      ]);
      return response == null
          ? const MeasurementUnavailable()
          : _endpoint._decode(response);
    } on Object {
      return const MeasurementUnavailable();
    } finally {
      timer.cancel();
      client?.close();
    }
  }
}
