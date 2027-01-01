import 'package:completion_openai/src/open_ai_chat_body.dart';
import 'package:completion_openai/src/open_ai_dialect.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:openai_dart/openai_dart.dart' as openai;

/// Talks to any server that speaks `POST /chat/completions` with
/// server-sent-event streaming, using openai_dart for the wire format.
final class OpenAiCompletionClient implements CompletionClient {
  /// Every completion gets its own client from [clientFactory] because
  /// aborting a stream closes the client that carried it.
  OpenAiCompletionClient({
    required this.baseUrl,
    required http.Client Function() clientFactory,
    this.apiKey,
    this.headers = const {},
    this.dialect = const StandardOpenAiDialect(),
  }) : _clientFactory = clientFactory,
       _config = openai.OpenAIConfig(
         baseUrl: baseUrl.toString(),
         authProvider: switch (apiKey) {
           null => null,
           final apiKey => openai.ApiKeyProvider(apiKey),
         },
         defaultHeaders: headers,
         retryPolicy: const openai.RetryPolicy(maxRetries: 0),
       );

  /// Base URL up to and including the API version segment.
  final Uri baseUrl;

  static const _cancelled = CompletionFailure(
    kind: CompletionFailureKind.cancelled,
    message: 'Completion cancelled.',
  );

  /// Bearer token sent with every request, when the server wants one.
  final String? apiKey;

  /// Extra headers sent with every request.
  final Map<String, String> headers;

  /// The server's extensions to the base protocol.
  final OpenAiDialect dialect;

  final http.Client Function() _clientFactory;
  final openai.OpenAIConfig _config;

  @override
  Stream<CompletionEvent> complete(
    CompletionRequest request, {
    CancellationToken cancellationToken = CancellationToken.none,
    LaunchPermit? permit,
  }) async* {
    if (cancellationToken.isCancellationRequested) {
      yield const CompletionFailed(_cancelled);
      return;
    }
    final abort = cancellationToken.cancelled;
    final writer = dialect;
    final hasImages = request.hasImages;
    if (hasImages && writer is! OpenAiImageDialect) {
      yield const CompletionFailed(
        CompletionFailure(
          kind: CompletionFailureKind.badRequest,
          message: 'This endpoint does not accept image input.',
        ),
      );
      return;
    }
    final extensions = dialect.extensionsFor(request);
    http.Request? encoded;
    if (hasImages) {
      final result = await _imageBody(
        writer as OpenAiImageDialect,
        request,
        extensions,
        abort,
      );
      if (cancellationToken.isCancellationRequested) {
        yield const CompletionFailed(_cancelled);
        return;
      }
      switch (result) {
        case OpenAiImageRejected(:final failure):
          yield CompletionFailed(failure);
          return;
        case OpenAiImageBody(:final bytes):
          final url = baseUrl.replace(path: '${baseUrl.path}/chat/completions');
          encoded = http.Request('POST', url)
            ..followRedirects = false
            ..bodyBytes = bytes;
      }
    }
    final calls = _ToolCalls();
    openai.Usage? usage;
    openai.FinishReason? finish;
    String? responseId;
    final ledger = _TokenLedger();
    double? cost;
    final wire = _SendingClient(_clientFactory(), cancellationToken, permit);
    final client = openai.OpenAIClient(
      config: _config.copyWith(
        defaultHeaders: {..._config.defaultHeaders, ...extensions.headers},
      ),
      httpClient: wire,
      streamClientFactory: () => wire,
    );
    try {
      final chunks = _chunks(
        client.chat.completions,
        request,
        extensions,
        encoded,
        abort,
      );
      await for (final raw in chunks) {
        if (cancellationToken.isCancellationRequested) break;
        final event = openai.ChatStreamEvent.fromJson(raw);
        usage = event.usage ?? usage;
        final choice = event.firstChoice;
        if (choice != null) {
          responseId ??= event.id;
          if (finish != null ||
              (event.id != null && responseId != event.id) ||
              event.choices!.length != 1 ||
              (choice.index ?? 0) != 0 ||
              !calls.add(choice.delta, raw)) {
            yield _malformed('Ambiguous completion stream.');
            return;
          }
          finish = choice.finishReason;
        }
        ledger.read(raw);
        cost = _costOf(raw) ?? cost;
        yield* _progressEvents(raw);
        yield* _deltaEvents(event.firstChoice?.delta, ledger);
        for (final name in calls.takeAnnouncements()) {
          yield CompletionToolCallStarted(name: name);
        }
      }
    } on Object catch (error) {
      if (wire.refused || cancellationToken.isCancellationRequested) {
        yield const CompletionFailed(_cancelled);
        return;
      }
      if (dialect case final OpenAiErrorDialect decoder) {
        if (error case openai.ApiException(body: final body?, :final message)) {
          yield CompletionFailed(
            decoder.decodeError(body, message) ?? _failureFor(error),
          );
          return;
        }
      }
      yield CompletionFailed(_failureFor(error));
      return;
    } finally {
      client.close();
      wire.close();
    }
    if (cancellationToken.isCancellationRequested) {
      yield const CompletionFailed(_cancelled);
      return;
    }
    final group = calls.complete;
    if (finish == null) {
      yield _malformed('Missing completion finish reason.', group.lastOrNull);
      return;
    }
    final reason = _toStopReason(finish);
    if ((reason == CompletionStopReason.toolCalls) != group.isNotEmpty) {
      yield _malformed('Incomplete tool call group.', group.firstOrNull);
      return;
    }
    final ids = <String>{};
    for (final call in group) {
      if (call.id.trim().isEmpty ||
          !ids.add(call.id) ||
          call.name.trim().isEmpty ||
          call.arguments == null) {
        yield _malformed('Invalid tool call.', call);
        return;
      }
    }
    for (final call in group) {
      yield CompletionToolCallEmitted(
        call,
        tokens: ledger.toolCallTokens(call.id),
      );
    }
    if (usage != null) {
      yield CompletionUsageReported(
        promptTokens: usage.promptTokens,
        completionTokens: usage.completionTokens ?? 0,
        reasoningTokens: usage.completionTokensDetails?.reasoningTokens,
        cost: cost,
      );
    }
    yield CompletionFinished(reason);
  }

  static Future<OpenAiImageResult> _imageBody(
    OpenAiImageDialect writer,
    CompletionRequest request,
    OpenAiExtensions extensions,
    Future<void> abort,
  ) async {
    try {
      return await Future.any([
        abort.then<OpenAiImageResult>(
          (_) => const OpenAiImageRejected(_cancelled),
        ),
        OpenAiChatBody.images(writer, request, extensions),
      ]);
    } on Object {
      return const OpenAiImageRejected(
        CompletionFailure(
          kind: CompletionFailureKind.badRequest,
          message: 'Could not encode the image request.',
        ),
      );
    }
  }

  /// Every data frame must decode. Silently skipping a broken frame could
  /// hide a second invocation or part of a streamed argument.
  static Stream<Map<String, dynamic>> _chunks(
    openai.ChatCompletionsResource completions,
    CompletionRequest request,
    OpenAiExtensions extensions,
    http.Request? encoded,
    Future<void> abortTrigger,
  ) async* {
    final response = encoded == null
        ? await completions.sendStreamRequest(
            endpoint: '/chat/completions',
            body: OpenAiChatBody.text(request, extensions),
            abortTrigger: abortTrigger,
          )
        : await completions.sendStream(
            request: encoded,
            abortTrigger: abortTrigger,
          );
    if (response.statusCode >= 400) {
      throw completions.parseStreamError(
        response.statusCode,
        await response.stream.bytesToString(),
        response.headers['x-request-id'] ?? 'unknown',
      );
    }
    const parser = openai.SseParser();
    await for (final frame in parser.parseRaw(response.stream)) {
      if (frame.isDone) return;
      final json = frame.json;
      final error = json?['error'];
      if (frame.event == 'error' || error != null) {
        completions.throwInlineStreamError(
          json ?? {'_rawData': frame.data},
          frame.event,
          error,
        );
      }
      if (json == null) throw const FormatException('Malformed SSE frame.');
      yield json;
    }
  }

  static double? _costOf(Map<String, dynamic> raw) => switch (raw) {
    {'usage': {'cost': final num cost}} => cost.toDouble(),
    _ => null,
  };

  static Stream<CompletionEvent> _progressEvents(
    Map<String, dynamic> raw,
  ) async* {
    if (raw case {
      'prompt_progress':
          {
            'total': final int total,
            'processed': final int processed,
          } &&
          final progress,
    }) {
      final cached = switch (progress) {
        {'cache': final int cache} => cache,
        _ => 0,
      };
      yield CompletionPrefillProgressed(
        total: total - cached,
        imageStage: ImageStage.values.asNameMap()[progress['image_stage']],
        processed: processed - cached,
      );
    }
  }

  static Stream<CompletionEvent> _deltaEvents(
    openai.ChatDelta? delta,
    _TokenLedger ledger,
  ) async* {
    if (delta == null) {
      return;
    }
    final reasoning = delta.reasoningContent ?? delta.reasoning;
    if (reasoning != null && reasoning.isNotEmpty) {
      yield CompletionReasoningDelta(reasoning, tokens: ledger.claim());
    }
    final text = delta.content;
    if (text != null && text.isNotEmpty) {
      yield CompletionTextDelta(text, tokens: ledger.claim());
    }
    (delta.toolCalls ?? const []).forEach(ledger.claimForToolCall);
  }

  static CompletionFailed _malformed(
    String message, [
    CompletionToolCall? invalidCall,
  ]) => CompletionFailed(
    CompletionFailure(
      kind: CompletionFailureKind.malformedResponse,
      message: message,
      invalidCall: invalidCall,
    ),
  );

  static CompletionStopReason _toStopReason(openai.FinishReason reason) =>
      switch (reason) {
        openai.FinishReason.stop => CompletionStopReason.stop,
        openai.FinishReason.length => CompletionStopReason.length,
        openai.FinishReason.toolCalls ||
        openai.FinishReason.functionCall => CompletionStopReason.toolCalls,
        openai.FinishReason.contentFilter => CompletionStopReason.contentFilter,
        openai.FinishReason.unknown => CompletionStopReason.other,
      };

  static CompletionFailure _failureFor(Object error) => switch (error) {
    openai.AuthenticationException() ||
    openai.PermissionDeniedException() => _failure(
      CompletionFailureKind.auth,
      error,
    ),
    openai.RateLimitException() => _failure(
      CompletionFailureKind.rateLimit,
      error,
    ),
    openai.InternalServerException() => _failure(
      CompletionFailureKind.server,
      error,
    ),
    openai.ApiException(
      statusCode: 400,
      body: {'error': {'code': 'context_length_exceeded'}},
    ) =>
      _failure(CompletionFailureKind.contextLengthExceeded, error),
    openai.ApiException(:final statusCode) => _failure(
      statusCode >= 500
          ? CompletionFailureKind.server
          : CompletionFailureKind.badRequest,
      error,
    ),
    openai.AbortedException() => _failure(
      CompletionFailureKind.cancelled,
      error,
    ),
    openai.StreamException() => _failure(CompletionFailureKind.server, error),
    openai.ConnectionException() ||
    openai.RequestTimeoutException() ||
    http.ClientException() => _failure(CompletionFailureKind.network, error),
    _ => _failure(CompletionFailureKind.malformedResponse, error),
  };

  static CompletionFailure _failure(CompletionFailureKind kind, Object error) =>
      CompletionFailure(
        kind: kind,
        message: switch (error) {
          openai.OpenAIException(:final message) => message,
          http.ClientException(:final message) => message,
          _ => error.toString(),
        },
      );
}

/// Covers both stream routes. The SDK may prepare the body asynchronously.
final class _SendingClient extends http.BaseClient {
  _SendingClient(this._wire, this._cancellation, LaunchPermit? permit)
    : _permit = permit ?? LaunchPermit.unrestricted();

  final http.Client _wire;
  final CancellationToken _cancellation;
  final LaunchPermit _permit;
  bool refused = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.followRedirects = false;
    if (_cancellation.isCancellationRequested || !_permit.consume()) {
      refused = true;
      return Future.error(
        http.ClientException('Request authorization expired.'),
      );
    }
    return _wire.send(request);
  }

  @override
  void close() => _wire.close();
}

/// Keeps every wire index, including incomplete calls that would otherwise
/// disappear when a stream is reduced to its finished calls.
final class _ToolCalls {
  final _pending = <_PendingCall>[];
  int _announced = 0;

  Iterable<String> takeAnnouncements() sync* {
    while (_announced < _pending.length) {
      final name = _pending[_announced].name;
      if (name == null) return;
      _announced++;
      yield name;
    }
  }

  bool add(openai.ChatDelta delta, Map<String, dynamic> raw) {
    if (raw case {'choices': [{'delta': {'function_call': final Object _}}]}) {
      return false;
    }
    if (!delta.hasToolCalls) return true;
    if (raw case {
      'choices': [{'delta': {'tool_calls': final List<Object?> calls}}],
    }) {
      if (calls.any(
        (fragment) => fragment is! Map || fragment['index'] is! int,
      )) {
        return false;
      }
    }
    final indices = <int>{};
    for (final fragment in delta.toolCalls!) {
      final index = fragment.index;
      if (index < 0 || index > _pending.length || !indices.add(index)) {
        return false;
      }
      if (index == _pending.length) _pending.add(_PendingCall());
      final call = _pending[index];
      final id = fragment.id;
      final name = fragment.function?.name;
      if ((fragment.type != null && fragment.type != 'function') ||
          (id != null && call.id != null && id != call.id) ||
          (name != null && call.name != null && name != call.name)) {
        return false;
      }
      call.id ??= id;
      call.name ??= name;
      call.arguments.write(fragment.function?.arguments ?? '');
    }
    return true;
  }

  List<CompletionToolCall> get complete => [
    for (final call in _pending)
      CompletionToolCall(
        id: call.id ?? '',
        name: call.name ?? '',
        rawArguments: call.arguments.toString(),
      ),
  ];
}

final class _PendingCall {
  String? id;
  String? name;
  final arguments = StringBuffer();
}

/// Credits the generated tokens a server counts in its cumulative
/// `timings.predicted_n` to the deltas they decoded into. A chunk that carries
/// nothing passes its tokens on to the next one that does.
final class _TokenLedger {
  int? _predicted;
  var _unclaimed = 0;
  final _toolCallIds = <int, String>{};
  final _toolCallTokens = <String, int>{};

  void read(Map<String, dynamic> raw) {
    if (raw case {'timings': {'predicted_n': final int predicted}}) {
      _unclaimed += predicted - (_predicted ?? 0);
      _predicted = predicted;
    }
  }

  /// The tokens not yet credited to anything; null while the server has not
  /// counted any.
  int? claim() {
    if (_predicted == null) {
      return null;
    }
    final claimed = _unclaimed;
    _unclaimed = 0;
    return claimed;
  }

  void claimForToolCall(openai.ToolCallDelta fragment) {
    if (fragment.id case final id?) {
      _toolCallIds[fragment.index] = id;
    }
    final id = _toolCallIds[fragment.index];
    final tokens = claim();
    if (id != null && tokens != null) {
      _toolCallTokens.update(
        id,
        (held) => held + tokens,
        ifAbsent: () => tokens,
      );
    }
  }

  int? toolCallTokens(String id) => _toolCallTokens[id];
}
