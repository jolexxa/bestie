import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mappable/dart_mappable.dart';
import 'package:engine_completions/engine_completions.dart';
import 'package:local_server/src/chat/chat_request.dart';
import 'package:local_server/src/chat/chat_response.dart';
import 'package:local_server/src/model_host.dart';
import 'package:local_server/src/model_index_reader.dart';
import 'package:local_server/src/owner_session.dart';
import 'package:local_server/src/request_bodies.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:rxdart/rxdart.dart';
import 'package:server_lifecycle/server_lifecycle.dart';

const _modelsPath = '/v1/models';
const _chatPath = '/v1/chat/completions';
const _agentsPrefix = '/bestie/v1/agents/';

enum _ChatOperation { complete, measure }

typedef _Handler = Future<void> Function(HttpRequest request);

/// Answers the OpenAI routes and bestie's session, lease, and model routes.
final class LocalServer {
  LocalServer({
    required ModelHost host,
    required ModelIndexReader index,
    required OwnerSessions owners,
    required ServerLifetime lifetime,
    required ServerLog log,
    required String serverVersion,
    required int pid,
    required DateTime Function() now,
    required String Function() mintCompletionId,
  }) : _host = host,
       _index = index,
       _owners = owners,
       _lifetime = lifetime,
       _log = log,
       _serverVersion = serverVersion,
       _pid = pid,
       _now = now,
       _mintCompletionId = mintCompletionId {
    _statusSubscription = _host.statusChanges.listen(_onModelStatus);
  }

  final ModelHost _host;
  final ModelIndexReader _index;
  final OwnerSessions _owners;
  final ServerLifetime _lifetime;
  final ServerLog _log;
  final String _serverVersion;
  final int _pid;
  final DateTime Function() _now;
  final String Function() _mintCompletionId;
  late final StreamSubscription<ModelStatus> _statusSubscription;
  StreamSubscription<PoolSnapshot>? _poolSubscription;
  final _chats = RequestBodies(
    limit: maxChatBodyBytes,
    capacity: 2 * maxChatBodyBytes,
  );
  final _controls = RequestBodies(limit: 64 * 1024, capacity: 1024 * 1024);
  final _connections = <ClientConnection>{};
  final _answering = <Future<void>>{};

  /// Answers every request [server] receives until it closes.
  Future<void> serve(Stream<HttpRequest> server) async {
    await server.forEach((request) {
      final answer = _answer(request);
      _answering.add(answer);
      unawaited(answer.whenComplete(() => _answering.remove(answer)));
    });
  }

  /// Tells the owner the server stops for [reason], so the session ending
  /// next is no surprise.
  void announceClosing(ServerStopReason reason) =>
      _owners.send(SessionClosing(reason: reason));

  /// Ends every open connection, shuts the model host down so a load in
  /// flight is answered as interrupted, waits for every answer under way,
  /// and stops listening to the model.
  Future<void> close() async {
    await Future.wait([
      for (final connection in [..._connections]) connection.end(),
    ]);
    await _host.dispose();
    await Future.wait([..._answering]);
    await _statusSubscription.cancel();
    await _poolSubscription?.cancel();
  }

  /// Answers [request] as a connection that keeps the server up. The health
  /// probe is how clients look for a server, so it neither keeps one up nor
  /// ends its startup grace.
  Future<void> _answer(HttpRequest request) async {
    if (_lifetime.shuttingDown) return _shuttingDown(request);
    if (request.uri.path == bestieHealthPath) return _route(request);
    _lifetime.opened();
    try {
      await _route(request);
    } finally {
      _lifetime.closed();
    }
  }

  Future<void> _shuttingDown(HttpRequest request) => replyError(
    request,
    status: HttpStatus.serviceUnavailable,
    code: 'shutting_down',
    type: 'server_error',
    message: 'The server is shutting down.',
  );

  Future<void> _route(HttpRequest request) async {
    final path = request.uri.path;
    _log.info('${request.method} $path');
    final method = request.method;
    final handler = switch (path) {
      bestieHealthPath => _byMethod(method, get: _health),
      _modelsPath => _byMethod(method, get: _models),
      _chatPath => _byMethod(
        method,
        post: (r) => _chat(r, _ChatOperation.complete),
      ),
      bestieMeasurePath => _byMethod(
        method,
        post: (r) => _chat(r, _ChatOperation.measure),
      ),
      bestieSessionPath => _byMethod(method, get: _session),
      bestieGpuPath => _byMethod(method, post: _owned(_control(_gpu))),
      bestieModelPath => _byMethod(
        method,
        get: _modelStatus,
        post: _owned(_control(_loadModel)),
        delete: _owned(_unloadModel),
      ),
      _ when path.startsWith(_agentsPrefix) => _byMethod(
        method,
        post: _owned(_control(_openAgent)),
        delete: _owned(_closeAgent),
      ),
      _ => _notFound,
    };
    try {
      await handler(request);
    } on Object catch (error) {
      final reason = path == _chatPath || path == bestieMeasurePath
          ? 'Chat request failed.'
          : '$error';
      _log.error('${request.method} $path failed: $reason');
      await Future.sync(
        () => replyError(
          request,
          status: HttpStatus.internalServerError,
          code: 'internal_error',
          type: 'server_error',
          message: reason,
        ),
      ).then((_) {}, onError: (Object _) {});
    }
  }

  _Handler _byMethod(
    String method, {
    _Handler? get,
    _Handler? post,
    _Handler? delete,
  }) =>
      switch (method) {
        'GET' => get,
        'POST' => post,
        'DELETE' => delete,
        _ => null,
      } ??
      _methodNotAllowed;

  Future<void> _methodNotAllowed(HttpRequest request) => replyError(
    request,
    status: HttpStatus.methodNotAllowed,
    code: 'method_not_allowed',
    message: '${request.method} is not allowed on ${request.uri.path}.',
  );

  _Handler _owned(_Handler handler) =>
      (request) => _owners.authorizes(request.headers.value(bestieOwnerHeader))
      ? handler(request)
      : _ownerRequired(request);

  Future<void> _ownerRequired(HttpRequest request) => replyError(
    request,
    status: HttpStatus.forbidden,
    code: 'owner_required',
    message: 'Only the owner session may do this.',
  );

  Future<void> _notFound(HttpRequest request) => replyError(
    request,
    status: HttpStatus.notFound,
    code: 'not_found',
    message: 'No route for ${request.method} ${request.uri.path}.',
  );

  Future<void> _health(HttpRequest request) => replyEncoded(
    request,
    HealthResponse(
      protocolVersion: bestieProtocolVersion,
      serverVersion: _serverVersion,
      pid: _pid,
    ).toJson(),
  );

  Future<void> _models(HttpRequest request) async {
    final List<ModelIndexEntry> entries;
    switch (await _index.read()) {
      case ModelIndexRead(:final index, :final skippedEntries):
        if (skippedEntries > 0) {
          _log.error('Skipped $skippedEntries index entries it cannot load.');
        }
        entries = index.models;
      case ModelIndexMissing():
        entries = const [];
      case ModelIndexMalformed(:final message):
        return replyError(
          request,
          status: HttpStatus.internalServerError,
          code: 'index_unreadable',
          type: 'server_error',
          message: message,
        );
    }
    final loaded = _host.hosted?.entry.identity;
    final created = _now().millisecondsSinceEpoch ~/ 1000;
    await replyEncoded(
      request,
      BestieModelList(
        data: [
          for (final entry in entries)
            BestieModel(
              id: entry.localId,
              created: created,
              contextLength: entry.trainedContextLength,
              bestie: BestieModelFacts(
                loaded:
                    entry.unavailableProjectorId == null &&
                    entry.identity == loaded,
                reasoning: entry.reasoning,
                displayName: entry.displayName,
                fileType: entry.fileType,
                sizeBytes: entry.sizeBytes,
              ),
            ),
        ],
      ).toJson(),
    );
  }

  Future<void> _session(HttpRequest request) async {
    final pid =
        int.tryParse(request.headers.value(bestieOwnerPidHeader) ?? '') ?? 0;
    await _holding(request, (connection) async {
      switch (_owners.claim(pid: pid)) {
        case OwnerRefused(:final ownerPid):
          await connection.reply(
            ServerBusy(ownerPid: ownerPid).toJson(),
            status: ServerBusy.statusCode,
          );
        case OwnerGranted(:final owner):
          await _hostSession(connection, owner);
      }
    });
  }

  Future<void> _hostSession(ClientConnection connection, Owner owner) async {
    _log.info('Owner session opened by pid ${owner.pid}.');
    connection.startEvents();
    final forwarding = owner.events.listen(
      (event) => connection.send(jsonDecode(event.toJson())),
    );
    try {
      owner
        ..send(
          SessionOpened(
            ownerToken: owner.token,
            gpuBlock: _host.gpuBlock,
          ),
        )
        ..send(ModelStatusEvent(status: _host.status));
      final runtime = _host.hosted?.model.runtime;
      if (runtime != null) owner.send(_poolEvent(runtime.pool));
      await connection.closed;
    } finally {
      await forwarding.cancel();
      await owner.revoke();
      await _host.ownerLeft();
      final released = await _host.hosted?.model.runtime.closeAll();
      if (released != null && !released.confirmed) {
        _log.error('Lease cleanup incomplete. Unloading the model.');
        await _host.unload();
      }
      _owners.release(owner);
      _log.info('Owner session closed.');
    }
  }

  /// Takes [request]'s connection for [work], ending it however the work
  /// ends.
  Future<void> _holding(
    HttpRequest request,
    Future<void> Function(ClientConnection connection) work,
  ) async {
    final connection = await ClientConnection.take(request);
    _connections.add(connection);
    try {
      await work(connection);
    } finally {
      await connection.end();
      _connections.remove(connection);
    }
  }

  void _onModelStatus(ModelStatus status) {
    _owners.send(ModelStatusEvent(status: status));
    unawaited(_poolSubscription?.cancel());
    _poolSubscription = _host.hosted?.model.runtime.poolChanges
        .throttleTime(_poolInterval, trailing: true)
        .listen((pool) => _owners.send(_poolEvent(pool)));
  }

  /// The most often the owner hears how the pool changed while agents
  /// generate. The trailing snapshot of each interval is always sent, so the
  /// owner ends up with the settled pool.
  static const _poolInterval = Duration(milliseconds: 100);

  static PoolSnapshotEvent _poolEvent(PoolSnapshot pool) => PoolSnapshotEvent(
    contextSize: pool.contextSize,
    maxAgents: pool.maxAgents,
    borrowedTokens: pool.borrowedTokens,
    agents: [
      for (final agent in pool.agents)
        PoolAgent(
          id: agent.id,
          kind: switch (agent) {
            PrimaryPoolLease() => AgentLeaseKind.primary,
            SubagentPoolLease() => AgentLeaseKind.subagent,
          },
          claimedTokens: agent.claimedTokens,
          usedTokens: agent.usedTokens,
          pendingTokens: agent.pendingTokens,
        ),
    ],
  );

  Future<void> _modelStatus(HttpRequest request) =>
      replyEncoded(request, _host.status.toJson());

  _Handler _control(Future<void> Function(HttpRequest, String) handler) =>
      (request) => _controls.handle(
        request,
        (body) => _owned((r) => handler(r, body))(request),
      );

  Future<void> _gpu(HttpRequest request, String body) async {
    final GpuCommand command;
    try {
      command = GpuCommandMapper.fromJson(body);
    } on MapperException catch (error) {
      return _invalidBody(request, error.message);
    } on FormatException catch (error) {
      return _invalidBody(request, error.message);
    }
    final reply = await _host.control(command);
    await replyEncoded(request, reply.toJson());
  }

  Future<void> _loadModel(HttpRequest request, String body) async {
    final ModelLoadRequest load;
    try {
      load = ModelLoadRequestMapper.fromJson(body);
    } on MapperException catch (error) {
      return _invalidBody(request, error.message);
    } on FormatException catch (error) {
      return _invalidBody(request, error.message);
    }
    switch (await _host.load(load)) {
      case ModelLoadSucceeded(:final ready):
        await replyEncoded(request, ready.toJson());
      case ModelLoadRejected(:final reason, :final message):
        await replyError(
          request,
          status: switch (reason) {
            ModelLoadRejection.invalidRequest => HttpStatus.badRequest,
            ModelLoadRejection.unknownModel => HttpStatus.notFound,
            ModelLoadRejection.indexUnreadable =>
              HttpStatus.internalServerError,
          },
          code: switch (reason) {
            ModelLoadRejection.invalidRequest => 'invalid_request',
            ModelLoadRejection.unknownModel => 'model_not_found',
            ModelLoadRejection.indexUnreadable => 'index_unreadable',
          },
          message: message,
        );
      case ModelLoadFailed(:final reason):
        await replyError(
          request,
          status: HttpStatus.internalServerError,
          code: 'model_load_failed',
          type: 'server_error',
          message: reason,
        );
      case ModelLoadInterrupted():
        await replyError(
          request,
          status: HttpStatus.serviceUnavailable,
          code: 'shutting_down',
          type: 'server_error',
          message: 'The server shut down before the model loaded.',
        );
    }
  }

  Future<void> _unloadModel(HttpRequest request) async {
    if (!await _host.unload()) {
      return replyError(
        request,
        status: HttpStatus.conflict,
        code: 'gpu_reserved',
        message: 'The GPU is reserved.',
      );
    }
    await replyEncoded(request, _host.status.toJson());
  }

  Future<void> _openAgent(HttpRequest request, String body) async {
    if (_host.admission case final ready?) {
      if (!await ready) return _modelNotLoaded(request);
      return _owned((r) => _openAgent(r, body))(request);
    }
    final runtime = _host.hosted?.model.runtime;
    if (runtime == null) return _modelNotLoaded(request);
    final AgentOpenRequest open;
    try {
      open = AgentOpenRequestMapper.fromJson(body);
    } on MapperException catch (error) {
      return _invalidBody(request, error.message);
    } on FormatException catch (error) {
      return _invalidBody(request, error.message);
    }
    final agentId = _agentIdOf(request);
    final owner = _owners.owner!;
    if (!owner.beginOpen(agentId)) {
      return replyError(
        request,
        status: HttpStatus.conflict,
        code: 'allocation_unavailable',
        message: 'Allocation is retiring or already opening.',
      );
    }
    final AgentOpenOutcome outcome;
    try {
      outcome = await switch (open.kind) {
        AgentLeaseKind.primary => runtime.openPrimary(agentId),
        AgentLeaseKind.subagent => runtime.openSubagent(agentId),
      };
    } finally {
      owner.finishOpen(agentId);
    }
    final AgentOpenResult result;
    switch (outcome) {
      case AgentLeaseOpened(:final claimedTokens):
        result = AgentOpened(claimedTokens: claimedTokens);
      case AgentLeaseNoCapacity():
        result = const AgentNoCapacity();
      case AgentLeaseInsufficientClaim():
        result = const AgentInsufficientClaim();
      case AgentLeaseFailed(:final message):
        return replyError(
          request,
          status: HttpStatus.internalServerError,
          code: 'lease_failed',
          type: 'server_error',
          message: message,
        );
    }
    await replyEncoded(request, result.toJson());
  }

  Future<void> _closeAgent(HttpRequest request) async {
    final runtime = _host.hosted?.model.runtime;
    if (runtime == null) return _modelNotLoaded(request);
    final agentId = _agentIdOf(request);
    await _owners.owner!.retire(agentId);
    switch (await runtime.close(agentId)) {
      case AgentClosePending():
        request.response.statusCode = HttpStatus.accepted;
        await request.response.close();
      case AgentCloseFailed(:final message):
        await replyError(
          request,
          status: HttpStatus.internalServerError,
          code: 'lease_failed',
          type: 'server_error',
          message: message,
        );
      case AgentLeaseClosed():
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
      case AgentLeaseUnknown():
        await replyError(
          request,
          status: HttpStatus.notFound,
          code: 'agent_not_found',
          message: 'No lease is open for agent $agentId.',
        );
    }
  }

  static String _agentIdOf(HttpRequest request) =>
      Uri.decodeComponent(request.uri.path.substring(_agentsPrefix.length));

  Future<void> _chat(HttpRequest request, _ChatOperation operation) async {
    final agentId = request.headers.value(bestieAgentHeader);
    final tag = request.headers.value(bestieImageHeader);
    final token = request.headers.value(bestieOwnerHeader);
    final owner = _owners.owner;
    final hosted = _host.hosted;
    final requiresOwner =
        operation == _ChatOperation.measure || agentId != null;
    if ((requiresOwner && !_owners.authorizes(token)) ||
        (tag != null && agentId == null)) {
      return _ownerRequired(request);
    }
    if (tag != null) {
      final status = _host.status;
      if (status is! ModelReady ||
          !status.supportsImages ||
          status.identity.imageLoadTag != tag) {
        return _invalidBody(
          request,
          'The requested image model is not loaded.',
        );
      }
    }
    await _chats.handle(request, (body) async {
      final parsed = await ChatRequestParser.read(body, images: tag != null);
      if (parsed case ChatRequestInvalid(:final message)) {
        return _invalidBody(request, message);
      }
      if (hosted == null) {
        return _modelNotLoaded(request);
      }
      await _serveChat(
        operation,
        request,
        (parsed as ChatRequestParsed).request,
        hosted,
        agentId,
        isCurrent: () =>
            identical(hosted, _host.hosted) &&
            (!requiresOwner || identical(owner, _owners.owner)),
      );
    });
  }

  Future<void> _serveChat(
    _ChatOperation operation,
    HttpRequest request,
    ChatRequest chat,
    HostedModel hosted,
    String? agentId, {
    required bool Function() isCurrent,
  }) async {
    final entry = hosted.entry;
    final model = chat.model;
    if (model != null && model != entry.localId) {
      return replyError(
        request,
        status: HttpStatus.notFound,
        code: 'model_not_found',
        message: 'The requested model is not loaded.',
      );
    }
    await _holding(request, (connection) async {
      while (_host.admission != null) {
        final ready = _host.admission!;
        final admitted = await Future.any([
          ready,
          connection.closed.then<bool?>((_) => null),
        ]);
        if (admitted == null) return;
        if (!admitted) {
          return _rejectCompletion(
            connection,
            const EngineCompletionRejected(
              reason: EngineCompletionRejection.suspended,
              message: 'Local inference could not resume.',
            ),
          );
        }
      }
      if (!isCurrent()) return _sessionChanged(connection);
      final prompt = EngineCompletionRequest(
        agentId: agentId,
        messages: chat.messages,
        compactionRatio: chat.compactionRatio,
        tools: chat.tools,
        reasoningMode: chat.reasoningModeFor(entry.reasoning),
        sampling: chat.samplingOver(entry.defaultSampling),
        maxTokens: chat.maxTokens,
        stopSequences: chat.stopSequences,
      );
      final runtime = hosted.model.runtime;
      if (operation == _ChatOperation.measure) {
        final result = await Future.any([
          runtime.measure(prompt),
          connection.closed.then<EnginePromptMeasurement?>((_) => null),
        ]);
        if (result == null) return;
        if (!isCurrent()) return _sessionChanged(connection);
        return switch (result) {
          EngineCompletionRejected() => _rejectCompletion(connection, result),
          EnginePromptMeasured(:final promptTokens, :final effectiveLimit) =>
            connection.reply(
              jsonEncode({
                bestiePromptTokensField: promptTokens,
                bestieEffectiveLimitField: effectiveLimit,
              }),
            ),
        };
      }
      final started = await runtime.complete(prompt);
      final response = ChatResponse(
        id: 'chatcmpl-${_mintCompletionId()}',
        model: entry.localId,
        created: _now().millisecondsSinceEpoch ~/ 1000,
        includeUsage: chat.includeUsage,
        returnProgress: chat.returnProgress,
        timingsPerToken: chat.timingsPerToken,
      );
      switch (started) {
        case EngineCompletionRejected():
          await _rejectCompletion(connection, started);
        case EngineCompletionStarted(:final events) when chat.stream:
          await _streamCompletion(
            connection,
            _logged(events, agentId),
            response,
          );
        case EngineCompletionStarted(:final events):
          await _wholeCompletion(
            connection,
            _logged(events, agentId),
            response,
          );
      }
    });
  }

  Future<void> _sessionChanged(ClientConnection connection) => connection.reply(
    jsonEncode(
      openAiError(
        code: 'session_changed',
        type: 'invalid_request_error',
        message: 'The model or owner changed during the request.',
      ),
    ),
    status: HttpStatus.conflict,
  );

  Stream<EngineCompletionEvent> _logged(
    Stream<EngineCompletionEvent> events,
    String? agentId,
  ) => events.map((event) {
    switch (event) {
      case EngineCompletionFinished(:final reason, :final usage):
        _log.info(
          'Completion for ${agentId ?? 'a borrowed sequence'} finished '
          '(${reason.name}): ${usage.promptTokens} prompt tokens, '
          '${usage.cachedTokens} reused, ${usage.completionTokens} generated.',
        );
      case EngineCompletionFailed(:final failure, :final message):
        _log.error(
          'Completion for ${agentId ?? 'a borrowed sequence'} failed '
          '(${failure.name}): $message',
        );
      case EngineCompletionPrefillProgressed() ||
          EngineCompletionReasoningDelta() ||
          EngineCompletionTextDelta() ||
          EngineCompletionToolCalled():
        break;
    }
    return event;
  });

  Future<void> _streamCompletion(
    ClientConnection connection,
    Stream<EngineCompletionEvent> events,
    ChatResponse response,
  ) {
    connection
      ..startEvents()
      ..send(response.opening);
    return _relay(
      connection,
      events,
      onEvent: (event) => response.chunksFor(event).forEach(connection.send),
      onDone: connection.finish,
    );
  }

  Future<void> _wholeCompletion(
    ClientConnection connection,
    Stream<EngineCompletionEvent> events,
    ChatResponse response,
  ) {
    final collected = <EngineCompletionEvent>[];
    return _relay(
      connection,
      events,
      onEvent: collected.add,
      onDone: () => switch (collected.last) {
        final EngineCompletionFailed failed => connection.reply(
          jsonEncode(ChatResponse.errorFor(failed)),
          status: HttpStatus.internalServerError,
        ),
        _ => connection.reply(jsonEncode(response.whole(collected))),
      },
    );
  }

  /// Passes [events] on until they end or the client hangs up; hanging up
  /// cancels the completion.
  Future<void> _relay(
    ClientConnection connection,
    Stream<EngineCompletionEvent> events, {
    required void Function(EngineCompletionEvent event) onEvent,
    required Future<void> Function() onDone,
  }) async {
    final subscription = events.listen(
      onEvent,
      onError: (Object error) {
        _log.error('A completion broke: $error');
        unawaited(connection.end());
      },
      onDone: () => unawaited(onDone()),
    );
    await connection.closed;
    await subscription.cancel();
  }

  Future<void> _rejectCompletion(
    ClientConnection connection,
    EngineCompletionRejected rejection,
  ) {
    final reason = rejection.reason;
    return connection.reply(
      jsonEncode({
        bestieImageIndexField: ?rejection.image?.index,
        bestieImageIssueField: ?rejection.image?.kind.name,
        bestiePromptTokensField: ?rejection.promptTokens,
        bestieEffectiveLimitField: ?rejection.effectiveLimit,
        ...openAiError(
          message: rejection.message,
          type: switch (reason) {
            EngineCompletionRejection.engineFailed => 'server_error',
            _ => 'invalid_request_error',
          },
          code: switch (reason) {
            EngineCompletionRejection.unknownAgent => 'agent_not_found',
            EngineCompletionRejection.agentBusy => 'agent_busy',
            EngineCompletionRejection.noCapacity => 'no_capacity',
            EngineCompletionRejection.promptTooLarge =>
              'context_length_exceeded',
            EngineCompletionRejection.promptUnreadable => 'prompt_unreadable',
            EngineCompletionRejection.engineFailed => 'engine_failed',
            EngineCompletionRejection.suspended => 'inference_paused',
            EngineCompletionRejection.disposed => 'model_unloading',
          },
        ),
      }),
      status: switch (reason) {
        EngineCompletionRejection.unknownAgent => HttpStatus.notFound,
        EngineCompletionRejection.agentBusy => HttpStatus.conflict,
        EngineCompletionRejection.promptTooLarge ||
        EngineCompletionRejection.promptUnreadable => HttpStatus.badRequest,
        EngineCompletionRejection.engineFailed =>
          HttpStatus.internalServerError,
        EngineCompletionRejection.noCapacity ||
        EngineCompletionRejection.suspended ||
        EngineCompletionRejection.disposed => HttpStatus.serviceUnavailable,
      },
    );
  }

  Future<void> _modelNotLoaded(HttpRequest request) => replyError(
    request,
    status: HttpStatus.serviceUnavailable,
    code: 'model_not_loaded',
    type: 'server_error',
    message: 'No model is loaded.',
  );

  Future<void> _invalidBody(HttpRequest request, String message) => replyError(
    request,
    status: HttpStatus.badRequest,
    code: 'invalid_request',
    message: message,
  );
}
