import 'dart:async';
import 'dart:io';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agent_repository/agent_repository.dart';
import 'package:agentic_session/agentic_session.dart' show SessionRestored;
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/commands/acp/acp_agent.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:conversation_store/conversation_store.dart' as saved;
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
  _Prepared? _prepared;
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
    if (_prepared != null) throw acp.RequestError(-32000, 'Session opening.');
    final active = _session;
    final reuse =
        active != null && active.agentsUseCase.conversationId == sessionId;
    final result = reuse
        ? active.opening
        : await app.reserveConversation(directory, sessionId);
    final opening = switch (result) {
      final saved.ConversationOpened opening => opening,
      saved.ConversationAbsent() => throw acp.RequestError.sessionNotFound(
        sessionId!,
      ),
      saved.ConversationBusy() => throw acp.RequestError(
        -32000,
        'Conversation is in use.',
      ),
      saved.ConversationUnavailable(:final reason) => throw acp.RequestError(
        -32000,
        reason,
      ),
    };
    try {
      final head = reuse ? await _readHead(opening) : opening.restored;
      _checkConnection();
      if (head.draft != null) {
        throw acp.RequestError(
          -32000,
          'Resolve the rewind draft in Bestie before opening.',
        );
      }
      final plan = AcpSessionPlan(directory);
      _prepared = _Prepared(plan, opening, reuse: reuse);
      return plan;
    } on Object {
      if (!reuse) app.releaseOpening(opening);
      rethrow;
    }
  }

  Future<SessionRestored> _readHead(saved.ConversationOpened opening) async {
    final result = await opening.store.read();
    if (result is SessionRestored) return result;
    throw acp.RequestError(-32000, 'Conversation could not be read.');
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
    final prepared = _prepared;
    if (prepared == null ||
        !identical(prepared.plan, plan) ||
        _session != null) {
      throw acp.RequestError(-32000, 'Session opening is no longer current.');
    }
    final startup = _startup = Completer<void>();
    try {
      final revision = prepared.reuse
          ? await _readHead(prepared.opening)
          : prepared.opening.restored;
      _checkConnection();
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
      _prepared = null;
      final session = _session = switch (await AppSession.open(
        app,
        mode: AppSessionMode.acp,
        cancelled: startup.future,
        workingDirectory: plan.directory,
        reservation: prepared.opening,
        revision: revision,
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
  Future<void> close({AcpSessionPlan? next}) async {
    final session = _session;
    final prepared = _prepared;
    final continuing =
        !_disconnected && next != null && identical(next, prepared?.plan);
    final same =
        prepared != null && identical(prepared.opening, session?.opening);
    if (await session?.dispose(retainOpening: continuing && same)
        case RuntimeBindingFailed(:final reason)) {
      _prepared = null;
      if (prepared != null && !same) app.releaseOpening(prepared.opening);
      throw acp.RequestError(
        -32000,
        'Agent release failed: ${reason.name}. Retry closing this session.',
      );
    }
    if (identical(_session, session)) _session = null;
    if (prepared != null && !continuing) {
      _prepared = null;
      if (!same) app.releaseOpening(prepared.opening);
    }
    if (!await app.retryCleanup()) {
      throw acp.RequestError(-32000, 'Session cleanup is pending.');
    }
  }
}

final class _Prepared {
  const _Prepared(this.plan, this.opening, {required this.reuse});
  final AcpSessionPlan plan;
  final saved.ConversationOpened opening;
  final bool reuse;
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
