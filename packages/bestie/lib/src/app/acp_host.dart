import 'dart:async';
import 'dart:io';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agent_repository/agent_repository.dart';
import 'package:bestie/src/acp/acp_agent.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:mcp_client/mcp_client.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

@model
final class AcpHost implements AcpSessions {
  AcpHost(this.app, this.model);

  final AppContext app;
  final String? model;
  AppSession? _session;

  @override
  Future<AcpConversation> open(
    String directory,
    List<acp.StdioMcpServer> servers, {
    String? sessionId,
  }) async {
    if (!app.fileSystem.directory(directory).existsSync()) {
      throw acp.RequestError.invalidParams('Working directory does not exist.');
    }
    AgentSessionData? history;
    if (sessionId != null) {
      history = await app.conversationStore.load(
        sessionId,
        agentId: primaryAgentSessionId,
      );
      if (history == null ||
          history.conversationId != sessionId ||
          history.agentId != primaryAgentSessionId) {
        throw acp.RequestError.sessionNotFound(sessionId);
      }
    }
    final status = await app.selectModel(model);
    switch (status) {
      case ProviderStatusReady():
        break;
      case ProviderStatusFailed(:final failure):
        throw acp.RequestError(-32000, failure.message);
      default:
        throw acp.RequestError(-32000, 'No valid provider:model selected.');
    }
    try {
      final session = _session = await AppSession.open(
        app,
        workingDirectory: directory,
        history: history,
        grantScope: WriteGrantScope.session,
        servers: [
          for (final spec in servers)
            McpServer(
              name: spec.name,
              command: spec.command,
              args: spec.args,
              environment: {for (final pair in spec.env) pair.name: pair.value},
            ),
        ],
      );
      if (await session.agentsUseCase.binding is! RuntimeBound) {
        throw acp.RequestError(-32000, 'Could not start the primary agent.');
      }
      return AcpConversation(session.agentsUseCase, session.sandboxUseCase);
    } on Object {
      await close();
      rethrow;
    }
  }

  @override
  Future<void> close() async {
    final session = _session;
    _session = null;
    await session?.dispose();
  }
}

Future<void> serveAcp(AppContext app, String? model) async {
  final agent = AcpAgent(AcpHost(app, model));
  final client = agent.connect(acp.ndJsonStream(stdin, stdout));
  final signals = [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ].map((signal) => signal.watch().listen((_) => client.close())).toList();
  try {
    await client.closed;
  } finally {
    for (final signal in signals) {
      await signal.cancel();
    }
    await agent.dispose();
  }
}
