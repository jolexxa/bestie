import 'dart:async';
import 'dart:io';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agent_repository/agent_repository.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/commands/acp/acp_agent.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:intentions/intentions.dart';
import 'package:mcp_client/mcp_client.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

@PartOf(CommandHost)
final class AcpHost implements AcpSessions {
  AcpHost(this.app, this.model, {this.allowUnsandboxedRequests = false});
  final bool allowUnsandboxedRequests;

  final AppContext app;
  final String? model;
  AppSession? _session;
  Completer<void>? _startup;
  bool _disconnected = false;

  @override
  void disconnect() {
    if (_disconnected) return;
    _disconnected = true;
    _startup?.complete();
    app.providerSession.cancelStartup();
  }

  void _checkConnection() {
    if (_disconnected) throw acp.RequestError(-32000, 'Client disconnected.');
  }

  @override
  Future<AcpSessionPlan> prepare(String directory, String? sessionId) async {
    _checkConnection();
    if (!app.fileSystem.directory(directory).existsSync()) {
      throw acp.RequestError.invalidParams('Working directory does not exist.');
    }
    if (sessionId == null) return AcpSessionPlan(directory);
    final restored = await AgentRepository.restore(
      app.conversationStore,
      sessionId,
      active: _session?.agentRepository,
    );
    return switch (restored) {
      ConversationRestored(:final history) => AcpSessionPlan(
        directory,
        history: history,
      ),
      InvalidConversationId() => throw acp.RequestError.invalidParams(
        'Invalid conversation ID.',
      ),
      ConversationNotFound() => throw acp.RequestError.sessionNotFound(
        sessionId,
      ),
      ConversationUnreadable() => throw acp.RequestError(
        -32000,
        'Conversation could not be read.',
      ),
    };
  }

  static Future<void> checkSandbox(SandboxUseCase sandbox) async {
    switch (await sandbox.startup) {
      case SandboxDisabled():
        return;
      case SandboxReady(:final notice):
        if (notice != null) stderr.writeln(notice);
        return;
      case SandboxInitializationFailed(:final reason):
        throw acp.RequestError(
          -32000,
          'Sandbox initialization failed: $reason',
        );
      case SandboxAwaitingInitialization():
      case SandboxInitializationSkipped():
        throw acp.RequestError(
          -32000,
          'Open Bestie interactively in this workspace '
          'to initialize the sandbox, then retry.',
        );
    }
  }

  @override
  Future<AcpConversation> open(
    AcpSessionPlan plan,
    List<McpServer> servers,
  ) async {
    _checkConnection();
    final startup = _startup = Completer<void>();
    try {
      final status = await Future.any([
        app.providerSession.select(model),
        startup.future.then((_) => const ProviderStatusUnconfigured()),
      ]);
      _checkConnection();
      switch (status) {
        case ProviderStatusReady():
          break;
        case ProviderStatusFailed(:final failure):
          throw acp.RequestError(-32000, failure.message);
        default:
          throw acp.RequestError(-32000, 'No valid provider:model selected.');
      }
      final session = _session = switch (await AppSession.open(
        app,
        mode: AppSessionMode.acp,
        cancelled: startup.future,
        workingDirectory: plan.directory,
        history: plan.history,
        grantScope: GrantScope.session,
        allowUnsandboxedRequests: allowUnsandboxedRequests,
        launch: McpLaunch(servers, const {}),
      )) {
        final AppSession session => session,
        AppSessionCancelled() => throw acp.RequestError(
          -32000,
          'Session startup cancelled.',
        ),
        AppSessionFailed(:final reason) => throw acp.RequestError(
          -32000,
          reason,
        ),
      };
      _checkConnection();
      await Future.any([checkSandbox(session.sandboxUseCase), startup.future]);
      _checkConnection();
      final binding = await Future.any<Object?>([
        session.agentsUseCase.binding,
        startup.future.then((_) => null),
      ]);
      _checkConnection();
      if (binding is! RuntimeBound) {
        throw acp.RequestError(-32000, 'Could not start the primary agent.');
      }
      return AcpConversation(
        session.agentsUseCase,
        session.sandboxUseCase,
        allowUnsandboxedRequests: allowUnsandboxedRequests,
      );
    } on Object {
      await close();
      rethrow;
    } finally {
      _startup = null;
    }
  }

  @override
  Future<void> close() async {
    final session = _session;
    if (await session?.dispose() case RuntimeBindingFailed(:final reason)) {
      throw acp.RequestError(
        -32000,
        'Agent release failed: ${reason.name}. Retry closing this session.',
      );
    }
    if (identical(_session, session)) _session = null;
  }
}

Future<void> serveAcp(
  AppContext app,
  String? model, {
  required bool allowUnsandboxedRequests,
}) async {
  final host = AcpHost(
    app,
    model,
    allowUnsandboxedRequests: allowUnsandboxedRequests,
  );
  final agent = AcpAgent(host);
  final client = agent.connect(acp.ndJsonStream(stdin, stdout));
  final signals = [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ].map((signal) => signal.watch().listen((_) => client.close())).toList();
  try {
    await client.closed;
  } finally {
    try {
      await agent.dispose();
    } finally {
      for (final signal in signals) {
        await signal.cancel();
      }
    }
  }
}
