import 'dart:async';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/app/models/app_metadata.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:mcp_client/mcp_client.dart';
import 'package:path/path.dart' as p;
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

@model
final class AcpSessionPlan {
  const AcpSessionPlan(this.directory, {this.history});
  final String directory;
  final AgentSessionData? history;
}

/// The application owns the session graph and its lifetime.
abstract interface class AcpSessions {
  Future<AcpSessionPlan> prepare(String directory, String? sessionId);
  Future<AcpConversation> open(
    AcpSessionPlan plan,
    List<McpServer> servers,
  );
  Future<void> close();
}

@viewModel
class AcpConversation {
  AcpConversation(
    this.agents,
    this.sandbox, {
    this.allowUnsandboxedRequests = false,
  });
  final bool allowUnsandboxedRequests;

  final AgentsUseCase agents;
  final SandboxUseCase sandbox;

  String get id => agents.conversationId;
  Completer<void>? _permission;
  String? _pendingId;

  void _withdraw({bool cancel = false}) {
    final requestId = _pendingId;
    _pendingId = null;
    if (cancel && requestId != null) sandbox.withdrawApproval(requestId);
    if (_permission case final pending? when !pending.isCompleted) {
      pending.complete();
    }
    _permission = null;
  }

  Future<void> _ask(acp.AppContext client, ApprovalRequest ask) async {
    if (ask is CommandApproval && !allowUnsandboxedRequests) {
      sandbox.approvalUnavailable(ask.id);
      return;
    }
    _pendingId = ask.id;
    final cancelled = _permission = Completer<void>();
    final timer = Timer(const Duration(minutes: 2), () {
      if (!cancelled.isCompleted) cancelled.complete();
    });
    bool? allow;
    try {
      final allowId = ask is CommandApproval ? 'once-${ask.id}' : 'session';
      final title = switch (ask) {
        CommandApproval() =>
          '${ask.prompt}\nRequested by ${ask.agentId}\nReason: ${ask.reason}',
        FilesystemApproval() =>
          '${ask.create ? "Create directory and " : ""}Allow agents to '
              '${ask.rights} ${ask.path}\nRequested by ${ask.agentId}\n'
              'Reason: ${ask.reason}',
      };
      final params = acp.RequestPermissionRequest(
        sessionId: id,
        toolCall: acp.ToolCallUpdate(
          toolCallId: ask.callId ?? ask.id,
          title: approvalText(title),
          status: acp.ToolCallStatus.pending,
        ),
        options: [
          acp.PermissionOption(
            optionId: allowId,
            name: switch (ask) {
              CommandApproval() => 'Allow once outside the sandbox',
              FilesystemApproval() =>
                'Allow all agents to ${ask.rights} '
                    '${approvalText(ask.path)} for this session',
            },
            kind: ask is CommandApproval
                ? acp.PermissionOptionKind.allowOnce
                : acp.PermissionOptionKind.allowAlways,
          ),
          acp.PermissionOption(
            optionId: 'deny',
            name: 'Deny this request',
            kind: acp.PermissionOptionKind.rejectOnce,
          ),
        ],
      );
      final response = await client.request<Map<String, dynamic>>(
        'session/request_permission',
        params: params.toJson(),
        cancellation: cancelled.future,
        stopWaitingOnCancel: true,
      );
      allow = switch (acp.RequestPermissionResponse.fromJson(
        response,
      ).outcome) {
        acp.SelectedOutcome(:final optionId) when optionId == allowId => true,
        acp.SelectedOutcome(optionId: 'deny') => false,
        _ => null,
      };
    } on Object {
      allow = null;
    } finally {
      timer.cancel();
      if (identical(_permission, cancelled)) {
        _permission = null;
        _pendingId = null;
        if (cancelled.isCompleted || allow == null) {
          sandbox.approvalUnavailable(ask.id);
        } else {
          sandbox.answerApproval(ask.id, allow: allow);
        }
      }
    }
  }

  late final StreamSubscription<TurnEvent> _events;
  late final StreamSubscription<ApprovalRequest?> _permissions;
  Future<void> _writes = Future.value();

  void listen(acp.AppContext client) {
    _events = agents.turnEvents.listen((event) {
      if (event is TurnEnded) return;
      _writes = _writes
          .then((_) => publish(client, event))
          .catchError(
            (Object error) => client.close(error),
          );
    });
    _permissions = sandbox.pendingApproval.listen((ask) {
      _withdraw();
      if (ask != null) unawaited(_ask(client, ask));
    });
  }

  Future<void> dispose() async {
    _withdraw(cancel: true);
    await _permissions.cancel();
    await _events.cancel();
    await _writes;
  }

  Future<acp.PromptResponse> run(String message) async {
    // Only a turn admitted after this request can finish its prompt.
    final endings = StreamIterator(agents.turnEvents.whereType<TurnEnded>());
    try {
      final next = endings.moveNext();
      if (!await agents.prompt(message)) {
        throw acp.RequestError(-32000, 'The agent is busy or unavailable.');
      }
      if (!await next) {
        throw acp.RequestError(-32000, 'Conversation closed during prompt.');
      }
      await _writes;
      return switch (endings.current) {
        TurnFinished() => acp.PromptResponse(
          stopReason: acp.StopReason.endTurn,
        ),
        TurnStopped() => acp.PromptResponse(
          stopReason: acp.StopReason.cancelled,
        ),
        TurnErrored(:final failure) => throw acp.RequestError(
          -32000,
          failure.summary,
        ),
      };
    } finally {
      await endings.cancel();
    }
  }

  Future<void> replay(acp.AppContext client) async {
    for (final entry in agents.history) {
      for (final block in entry.blocks) {
        switch (block) {
          case TranscriptParagraphBlock(:final text)
              when entry.role == Role.user:
            await _notify(
              client,
              acp.UserMessageChunkSessionUpdate(
                content: acp.TextContentBlock(text: text),
              ),
            );
          case TranscriptParagraphBlock(:final text)
              when entry.role == Role.assistant:
            await publish(client, TurnText(text));
          case TranscriptToolCallBlock(:final toolCall):
            await publish(client, TurnCall(toolCall));
          case TranscriptToolCallResponseBlock(:final response):
            await publish(client, TurnReply(response));
          default:
            continue;
        }
      }
    }
  }

  Future<void> publish(acp.AppContext client, TurnEvent event) {
    final update = switch (event) {
      TurnText(:final text) => acp.AgentMessageChunkSessionUpdate(
        content: acp.TextContentBlock(text: text),
      ),
      TurnCall(:final call) => acp.ToolCallSessionUpdate(
        toolCallId: call.id,
        title: call.name,
        status: acp.ToolCallStatus.inProgress,
        rawInput: call.arguments,
      ),
      TurnToolProgress(:final callId, :final update) =>
        acp.ToolCallUpdateSessionUpdate(
          toolCallId: callId,
          status: acp.ToolCallStatus.inProgress,
          title: switch (update.fraction) {
            final fraction? => '${update.label} ${(fraction * 100).floor()}%',
            null => update.label,
          },
        ),
      TurnReply(:final response) => acp.ToolCallUpdateSessionUpdate(
        toolCallId: response.callId,
        status: response is ToolCallSucceeded
            ? acp.ToolCallStatus.completed
            : acp.ToolCallStatus.failed,
        rawOutput: response.modelText,
        content: [
          acp.ContentToolCallContent(
            content: acp.TextContentBlock(text: response.modelText),
          ),
        ],
      ),
      TurnEnded() => throw StateError('Terminal events finish the prompt.'),
    };
    return _notify(client, update);
  }

  Future<void> _notify(acp.AppContext client, acp.SessionUpdate update) {
    return client.notify(
      'session/update',
      acp.SessionNotification(
        sessionId: id,
        update: update,
      ).toJson(),
    );
  }

  void cancel() {
    _withdraw(cancel: true);
    agents.cancel();
  }
}

@view
class AcpAgent {
  AcpAgent(this.sessions);

  final AcpSessions sessions;
  AcpConversation? _active;
  Future<void>? _opening;
  Future<acp.PromptResponse>? _turn;

  acp.AppContext connect(acp.AcpStream transport) =>
      (acp.agent()
            ..onRequestParsed(
              method: 'initialize',
              parse: _parse(acp.InitializeRequest.fromJson),
              handler: (_, _) => acp.InitializeResponse(
                protocolVersion: acp.acpProtocolVersion,
                agentInfo: acp.Implementation(
                  name: 'bestie',
                  version: AppMetadata.version,
                ),
                agentCapabilities: acp.AgentCapabilities(
                  loadSession: true,
                  mcpCapabilities: acp.McpCapabilities(http: true, sse: true),
                ),
              ),
            )
            ..onRequestParsed(
              method: 'session/new',
              parse: _parse(acp.NewSessionRequest.fromJson),
              handler: (request, client) async {
                await _replace(
                  client,
                  request.cwd,
                  request.mcpServers,
                  systemPrompt: request.systemPrompt,
                  directories: request.additionalDirectories,
                );
                return acp.NewSessionResponse(sessionId: _active!.id);
              },
            )
            ..onRequestParsed(
              method: 'session/load',
              parse: _parse(acp.LoadSessionRequest.fromJson),
              handler: (request, client) async {
                await _replace(
                  client,
                  request.cwd,
                  request.mcpServers,
                  sessionId: request.sessionId,
                  systemPrompt: request.systemPrompt,
                  directories: request.additionalDirectories,
                );
                return acp.LoadSessionResponse();
              },
            )
            ..onRequestParsed(
              method: 'session/prompt',
              parse: _parse(acp.PromptRequest.fromJson),
              handler: _prompt,
            )
            ..onNotificationParsed(
              method: 'session/cancel',
              parse: _parse(acp.CancelNotification.fromJson),
              handler: (request, _) {
                if (request.sessionId == _active?.id) {
                  _active?.cancel();
                }
              },
            ))
          .connect(transport);

  McpServer? _server(acp.McpServerBase wire) {
    if (wire is acp.StdioMcpServer) {
      final env = {for (final pair in wire.env) pair.name: pair.value};
      if (env.length != wire.env.length) return null;
      return McpServer(
        wire.name,
        McpStdio(command: wire.command, args: wire.args, environment: env),
      );
    }
    if (wire
        case acp.HttpMcpServer(:final name, :final url, :final headers) ||
            acp.SseMcpServer(:final name, :final url, :final headers)) {
      final values = {for (final pair in headers) pair.name: pair.value};
      if (values.length != headers.length) return null;
      return McpServer(
        name,
        wire is acp.HttpMcpServer ? McpHttp(url, values) : McpSse(url, values),
      );
    }
    return null;
  }

  Future<void> _replace(
    acp.AppContext client,
    String cwd,
    List<acp.McpServerBase> servers, {
    required acp.SystemPrompt? systemPrompt,
    required List<String>? directories,
    String? sessionId,
  }) async {
    _checkIdle();
    if (systemPrompt != null || (directories?.isNotEmpty ?? false)) {
      throw acp.RequestError.invalidParams('Unsupported session options.');
    }
    if (!p.isAbsolute(cwd)) {
      throw acp.RequestError.invalidParams('Expected an absolute cwd.');
    }
    final names = <String>{};
    final specs = <McpServer>[];
    for (final server in servers) {
      final spec = _server(server);
      if (spec == null || !spec.valid || !names.add(spec.name)) {
        throw acp.RequestError.invalidParams(
          'Invalid or duplicate MCP server.',
        );
      }
      specs.add(spec);
    }
    try {
      await (_opening = _open(
        p.normalize(cwd),
        List.unmodifiable(specs),
        client,
        sessionId,
      ));
    } finally {
      _opening = null;
    }
  }

  Future<void> _open(
    String cwd,
    List<McpServer> servers,
    acp.AppContext client,
    String? sessionId,
  ) async {
    final plan = await sessions.prepare(cwd, sessionId);
    await _close();
    final session = await sessions.open(plan, servers);
    try {
      if (sessionId != null) await session.replay(client);
      session.listen(client);
      _active = session;
    } on Object {
      await sessions.close();
      rethrow;
    }
  }

  Future<acp.PromptResponse> _prompt(
    acp.PromptRequest request,
    acp.AppContext client,
  ) async {
    _checkIdle();
    final session = _active;
    if (session == null || request.sessionId != session.id) {
      throw acp.RequestError.sessionNotFound(request.sessionId);
    }
    final message = request.prompt
        .map(
          (content) => switch (content) {
            acp.TextContentBlock(:final text) => text,
            acp.ResourceLinkContentBlock(:final uri, :final name) =>
              '$name <$uri>',
            _ => throw acp.RequestError.invalidParams('Unsupported content.'),
          },
        )
        .join('\n');
    if (message.trim().isEmpty) throw acp.RequestError.invalidParams();
    try {
      return await (_turn = session.run(message));
    } finally {
      _turn = null;
    }
  }

  void _checkIdle() {
    if (_opening != null || _turn != null) {
      throw acp.RequestError(-32000, 'Bestie is busy.');
    }
  }

  Future<void> dispose() async {
    try {
      await _opening;
    } on Object {
      // Startup failure has already been reported to the client.
    }
    _active?.cancel();
    await _close();
  }

  Future<void> _close() async {
    final session = _active;
    _active = null;
    try {
      await session?.dispose();
    } finally {
      await sessions.close();
    }
  }
}

acp.AppParamsParser<T> _parse<T>(T Function(Map<String, dynamic>) decode) =>
    (value) {
      if (value is! Map<String, dynamic>) {
        throw acp.RequestError.invalidParams();
      }
      return decode(value);
    };
