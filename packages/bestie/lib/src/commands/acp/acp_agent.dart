import 'dart:async';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:acp_repository/acp_repository.dart';
import 'package:acp_use_case/acp_use_case.dart';
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/app/models/app_metadata.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:mcp_client/mcp_client.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox_use_case/sandbox_use_case.dart';

@model
final class AcpSessionPlan {
  const AcpSessionPlan(this.directory);
  final String directory;
}

/// The application owns the session graph and its lifetime.
abstract interface class AcpSessions {
  Future<AcpSessionPlan> prepare(String directory, String? sessionId);
  Future<AcpConversation> open(
    AcpSessionPlan plan,
    List<McpServer> servers,
  );
  Future<void> close({AcpSessionPlan? next});
  void disconnect();
}

/// Borrows the application session until all protocol listeners are detached.
@PartOf(CommandHost)
class AcpConversation {
  AcpConversation(
    this.agents,
    this.sandbox, {
    this.allowUnsandboxedRequests = false,
  });

  final AgentsUseCase agents;
  final SandboxUseCase sandbox;
  final bool allowUnsandboxedRequests;
  String get id => agents.conversationId;

  late final AcpUseCase _messages;
  StreamSubscription<ApprovalRequest?>? _permissions;
  int? _prompt;

  Future<void> connect(acp.AppContext client, {required bool replay}) async {
    _messages = AcpUseCase(
      AcpRepository(client, sessionId: id),
      allowUnsandboxedRequests: allowUnsandboxedRequests,
    );
    if (replay) await _messages.replay(agents.history);
    _messages.listen(agents.sequencedEvents);
    _permissions = sandbox.pendingApproval.listen((ask) {
      if (ask == null) {
        _messages.withdraw();
      } else {
        unawaited(_ask(ask));
      }
    });
  }

  Future<void> _ask(ApprovalRequest ask) async {
    final answer = await _messages.ask(ask);
    if (_permissions == null) return;
    switch (answer) {
      case ApprovalAnswer.allowed:
        sandbox.answerApproval(ask.id, allow: true);
      case ApprovalAnswer.declined:
        sandbox.answerApproval(ask.id, allow: false);
      case ApprovalAnswer.unavailable:
        sandbox.approvalUnavailable(ask.id);
      case ApprovalAnswer.withdrawn:
        return;
    }
  }

  Future<acp.PromptResponse> run(String message) async {
    final reserved = agents.prompt(message);
    if (reserved is! PromptReserved) {
      throw acp.RequestError(-32000, 'The agent is busy or unavailable.');
    }
    final sequence = _prompt = reserved.sequence;
    final ending = _messages.expectTurn(sequence);
    final blocked = Completer<Never>();
    final saves = agents.promptSaveFailures.listen((_) {
      if (blocked.isCompleted) return;
      blocked.completeError(
        acp.RequestError(
          -32000,
          'Save pending. Reload the session to retry saving.',
        ),
      );
      cancel();
    });
    try {
      if (!await Future.any([reserved.accepted, blocked.future])) {
        if (_prompt == null) {
          return acp.PromptResponse(stopReason: acp.StopReason.cancelled);
        }
        throw acp.RequestError(-32000, 'Could not save the prompt.');
      }
      return switch (await Future.any([ending, blocked.future])) {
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
        null => throw acp.RequestError(
          -32000,
          'Conversation closed during prompt.',
        ),
      };
    } finally {
      _prompt = null;
      _messages.abandonTurn(sequence);
      await saves.cancel();
    }
  }

  void _withdraw() {
    if (_messages.withdraw() case final id?) sandbox.withdrawApproval(id);
  }

  void cancel() {
    final sequence = _prompt;
    if (sequence == null) return;
    _prompt = null;
    _withdraw();
    agents.cancelPrompt(sequence);
  }

  Future<void> dispose() async {
    final cancel = _permissions?.cancel();
    _permissions = null;
    _withdraw();
    try {
      await _messages.dispose();
    } finally {
      await cancel;
    }
  }
}

@PartOf(CommandHost)
class AcpAgent {
  AcpAgent(this.sessions);

  final AcpSessions sessions;
  AcpConversation? _active;
  Future<void>? _opening;
  Future<acp.PromptResponse>? _turn;
  Future<void>? _closing;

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
    _checkConnected();
    await _close(next: plan);
    _checkConnected();
    final session = await sessions.open(plan, servers);
    _checkConnected();
    try {
      await session.connect(client, replay: sessionId != null);
      _active = session;
    } on Object {
      try {
        await session.dispose();
      } finally {
        await sessions.close();
      }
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

  void _checkConnected() {
    if (_closing != null) {
      throw acp.RequestError(-32000, 'Client disconnected.');
    }
  }

  void _checkIdle() {
    _checkConnected();
    if (_opening != null || _turn != null) {
      throw acp.RequestError(-32000, 'Bestie is busy.');
    }
  }

  Future<void> dispose() =>
      _closing ??= _dispose().onError<Object>((error, stack) {
        _closing = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<void> _dispose() async {
    sessions.disconnect();
    try {
      await _opening;
    } on Object {
      // Startup failure has already been reported to the client.
    }
    _active?.cancel();
    await _close();
  }

  Future<void> _close({AcpSessionPlan? next}) async {
    final session = _active;
    _active = null;
    try {
      await session?.dispose();
    } on Object {
      await sessions.close();
      rethrow;
    }
    await sessions.close(next: next);
  }
}

acp.AppParamsParser<T> _parse<T>(T Function(Map<String, dynamic>) decode) =>
    (value) {
      if (value is! Map<String, dynamic>) {
        throw acp.RequestError.invalidParams();
      }
      return decode(value);
    };
