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
  final _transitions = SessionTransitions();
  _Session _state = const _Vacant();

  @override
  void disconnect() {
    if (_transitions.stopping) return;
    _transitions.stop();
    app.providerSession.cancelStartup();
  }

  void _checkConnection() {
    if (_transitions.stopping) {
      throw acp.RequestError(-32000, 'Client disconnected.');
    }
  }

  @override
  Future<AcpSessionPlan> prepare(String directory, String? sessionId) =>
      _transitions.run(() => _prepare(directory, sessionId));

  Future<AcpSessionPlan> _prepare(String directory, String? sessionId) async {
    _checkConnection();
    if (!app.fileSystem.directory(directory).existsSync()) {
      throw acp.RequestError.invalidParams('Working directory does not exist.');
    }
    final current = _state;
    if (current is _Pending) throw acp.RequestError(-32000, 'Session opening.');
    if (current is _ReleasePending) {
      throw acp.RequestError(-32000, 'Session cleanup is pending.');
    }
    final plan = AcpSessionPlan(directory);
    if (current is _Active && current.id == sessionId) {
      final head = await _readHead(current.session.opening);
      _validate(head);
      _state = _Reload(current, plan);
      return plan;
    }
    final opening = switch (await app.reserveConversation(
      directory,
      sessionId,
    )) {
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
      _validate(opening.restored);
      final ready = _Ready(plan, opening, opening.restored);
      _state = current is _Active ? _Switch(current, ready) : ready;
      return plan;
    } on Object {
      app.releaseOpening(opening);
      rethrow;
    }
  }

  void _validate(SessionRestored head) {
    _checkConnection();
    if (head.draft != null) {
      throw acp.RequestError(
        -32000,
        'Resolve the rewind draft in Bestie before opening.',
      );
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
  ) => _transitions.run(() => _open(plan, servers));

  Future<AcpConversation> _open(
    AcpSessionPlan plan,
    List<McpServer> servers,
  ) async {
    _checkConnection();
    final prepared = _state;
    if (prepared is! _Ready || !prepared.matches(plan)) {
      throw acp.RequestError(-32000, 'Session opening is no longer current.');
    }
    final cancelled = _transitions.cancelled;
    try {
      final status = await Future.any([
        app.providerSession.select(model),
        cancelled.then((_) => const ProviderStatusUnconfigured()),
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
      _state = const _Vacant();
      final session = switch (await AppSession.open(
        app,
        mode: AppSessionMode.acp,
        cancelled: cancelled,
        workingDirectory: plan.directory,
        reservation: prepared.opening,
        revision: prepared.revision,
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
      _state = _Active(session);
      _checkConnection();
      await Future.any([checkSandbox(session.sandboxUseCase), cancelled]);
      _checkConnection();
      final binding = await Future.any<Object?>([
        session.agentsUseCase.binding,
        cancelled.then((_) => null),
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
      await _close(null);
      rethrow;
    }
  }

  @override
  Future<void> close({AcpSessionPlan? next}) =>
      _transitions.run(() => _close(next));

  Future<void> _close(AcpSessionPlan? next) async {
    final current = _state;
    final successor = _transitions.stopping ? null : next;
    switch (current) {
      case _Vacant():
        break;
      case _Active(:final session) || _ReleasePending(:final session):
        await _retire(session);
      case _Ready():
        if (!current.matches(successor)) {
          _state = const _Vacant();
          app.releaseOpening(current.opening);
        }
      case _Switch(:final active, :final ready):
        try {
          await _retire(active.session);
        } finally {
          if (_state is _Vacant &&
              !_transitions.stopping &&
              ready.matches(successor)) {
            _state = ready;
          } else {
            app.releaseOpening(ready.opening);
          }
        }
      case _Reload(:final active, :final plan):
        if (!current.matches(successor)) {
          await _retire(active.session);
          break;
        }
        final opening = active.session.opening;
        _state = _ReleasePending(active.session);
        _requireRelease(await active.session.releaseForReload());
        _state = const _Vacant();
        try {
          final head = await _readHead(opening);
          _validate(head);
          _state = _Ready(plan, opening, head);
        } on Object {
          app.releaseOpening(opening);
          rethrow;
        }
    }
    if (!await app.retryCleanup()) {
      throw acp.RequestError(-32000, 'Session cleanup is pending.');
    }
  }

  Future<void> _retire(AppSession session) async {
    _state = _ReleasePending(session);
    _requireRelease(await session.dispose());
    _state = const _Vacant();
  }

  void _requireRelease(RuntimeBinding result) {
    if (result case RuntimeBindingFailed(:final reason)) {
      throw acp.RequestError(
        -32000,
        'Agent release failed: ${reason.name}. Retry closing this session.',
      );
    }
  }
}

sealed class _Session {
  const _Session();
}

final class _Vacant extends _Session {
  const _Vacant();
}

final class _Active extends _Session {
  const _Active(this.session);
  final AppSession session;
  String get id => session.agentsUseCase.conversationId;
}

final class _ReleasePending extends _Session {
  const _ReleasePending(this.session);
  final AppSession session;
}

sealed class _Pending extends _Session {
  const _Pending(this.plan);
  final AcpSessionPlan plan;

  bool matches(AcpSessionPlan? next) => identical(next, plan);
}

/// A separate opening is owned while the prior graph drains.
final class _Switch extends _Pending {
  _Switch(this.active, this.ready) : super(ready.plan);
  final _Active active;
  final _Ready ready;
}

/// Only the active session owns the lock until its runtime has drained.
final class _Reload extends _Pending {
  const _Reload(this.active, super.plan);
  final _Active active;
}

final class _Ready extends _Pending {
  const _Ready(super.plan, this.opening, this.revision);
  final saved.ConversationOpened opening;
  final SessionRestored revision;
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
