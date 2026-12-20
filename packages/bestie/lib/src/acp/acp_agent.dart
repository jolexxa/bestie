import 'dart:async';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/app/models/app_metadata.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// The application owns the session graph and its lifetime.
abstract interface class AcpSessions {
  Future<AcpConversation> open(String directory);
  Future<void> close();
}

@viewModel
class AcpConversation {
  AcpConversation(this.agents, this.sandbox);

  final AgentsUseCase agents;
  final SandboxUseCase sandbox;

  String get id => agents.conversationId;

  Future<acp.PromptResponse> run(
    String message,
    acp.AppContext client,
  ) async {
    final events = StreamIterator(agents.turnEvents);
    try {
      final next = events.moveNext();
      if (!await agents.prompt(message)) {
        throw acp.RequestError(-32000, 'The agent is busy or unavailable.');
      }
      var available = await next;
      while (available) {
        final event = events.current;
        switch (event) {
          case TurnFinished():
            return acp.PromptResponse(stopReason: acp.StopReason.endTurn);
          case TurnStopped():
            return acp.PromptResponse(stopReason: acp.StopReason.cancelled);
          case TurnErrored(:final failure):
            throw acp.RequestError(-32000, failure.summary);
          case TurnText(:final text):
            await client.notify(
              'session/update',
              acp.SessionNotification(
                sessionId: id,
                update: acp.AgentMessageChunkSessionUpdate(
                  content: acp.TextContentBlock(text: text),
                ),
              ).toJson(),
            );
          case TurnCall() || TurnReply():
            break;
        }
        available = await events.moveNext();
      }
      throw acp.RequestError(-32000, 'Conversation closed during prompt.');
    } finally {
      await events.cancel();
    }
  }

  void cancel() => agents.cancel();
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
                agentCapabilities: acp.AgentCapabilities(),
              ),
            )
            ..onRequestParsed(
              method: 'session/new',
              parse: _parse(acp.NewSessionRequest.fromJson),
              handler: (request, _) async {
                if (request.mcpServers.isNotEmpty ||
                    request.systemPrompt != null ||
                    (request.additionalDirectories?.isNotEmpty ?? false)) {
                  throw acp.RequestError.invalidParams(
                    'Unsupported session options.',
                  );
                }
                await _replace(request.cwd);
                return acp.NewSessionResponse(sessionId: _active!.id);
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
                if (_turn != null && request.sessionId == _active?.id) {
                  _active?.cancel();
                }
              },
            ))
          .connect(transport);

  Future<void> _replace(String cwd) async {
    _checkIdle();
    if (!p.isAbsolute(cwd)) {
      throw acp.RequestError.invalidParams('Expected an absolute cwd.');
    }
    try {
      await (_opening = _open(p.normalize(cwd)));
    } finally {
      _opening = null;
    }
  }

  Future<void> _open(String cwd) async {
    _active = null;
    await sessions.close();
    _active = await sessions.open(cwd);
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
      return await (_turn = session.run(message, client));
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
    await sessions.close();
    _active = null;
  }
}

acp.AppParamsParser<T> _parse<T>(T Function(Map<String, dynamic>) decode) =>
    (value) {
      if (value is! Map<String, dynamic>) {
        throw acp.RequestError.invalidParams();
      }
      return decode(value);
    };
