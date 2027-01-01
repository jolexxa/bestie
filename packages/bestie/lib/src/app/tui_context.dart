part of 'app_context.dart';

@model
sealed class TuiSessionState {
  const TuiSessionState();
}

@model
final class TuiOpening extends TuiSessionState {
  const TuiOpening();
}

@model
final class TuiUnavailable extends TuiSessionState {
  const TuiUnavailable(this.savedId, this.reason);

  final String? savedId;
  final String reason;
}

@model
final class TuiSession extends TuiSessionState {
  const TuiSession({
    required this.session,
    required this.providerUseCase,
    required this.mcpConfigUseCase,
    required this.commandsUseCase,
  });

  final AppSession session;
  final ProviderUseCase providerUseCase;
  final McpConfigUseCase mcpConfigUseCase;
  final CommandsUseCase commandsUseCase;
  String get openId => session.agentRepository.openId;
}

/// Serializes changes to the active conversation while retaining the workspace.
@model
final class TuiContext implements SessionReplacement {
  TuiContext._(this.app, this.appTerminalEnvironmentUseCase);

  final AppContext app;
  final AppTerminalEnvironmentUseCase appTerminalEnvironmentUseCase;
  final appInfo = const AppInfo(
    version: AppMetadata.version,
    description: AppMetadata.description,
  );
  late final credits = CreditsDocument(
    markdown: readCredits(app.fileSystem, app.platform),
  );
  late final _uiState = UiStateRepository(
    store: UiStateStore(
      file: app.platform.uiStateFile,
      fileSystem: app.fileSystem,
    ),
  );
  late final appUseCase = AppUseCase(uiState: _uiState);
  late final mascotUseCase = MascotUseCase(
    config: app.configRepository,
    configKeys: app.configKeys.mascot,
  );
  late final ShellRepository _terminals = app.shellRepository(
    app.platform.workingDirectory,
  );
  late final workspace = WorkspaceShellUseCase(
    repository: _terminals,
    environment: app.shellEnvironment(app.platform.workingDirectory),
    config: app.configUseCase,
    configKeys: app.configKeys.shell,
  );

  final _current = BehaviorSubject<TuiSessionState>.seeded(const TuiOpening());
  ValueStream<TuiSessionState> get sessions => _current.stream;
  AppSession? _attached;
  Future<void> _last = Future.value();
  Completer<void>? _startup;
  Future<void>? _workspaceClosed;
  Future<void>? _terminalRestored;
  Future<RuntimeBinding>? _closing;

  @override
  Future<LoadConversationResult> load(String openId, String savedId) =>
      _enqueue(openId, savedId);

  @override
  Future<LoadConversationResult> clear(String openId) => _enqueue(openId, null);

  Future<LoadConversationResult> retry(TuiUnavailable failure) =>
      _enqueue(null, failure.savedId, retry: failure);

  Future<LoadConversationResult> _enqueue(
    String? openId,
    String? savedId, {
    TuiUnavailable? retry,
  }) {
    final result = _last.then((_) => _replace(openId, savedId, retry));
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<LoadConversationResult> _replace(
    String? openId,
    String? savedId,
    TuiUnavailable? retry,
  ) async {
    final previous = _current.value;
    if (_closing != null ||
        !(previous is TuiSession && previous.openId == openId ||
            identical(previous, retry))) {
      return const ConversationSuperseded();
    }
    final active = _attached;
    if (previous is TuiSession &&
        savedId == previous.session.agentRepository.conversationId) {
      return const ConversationLoaded();
    }
    final reservation = await app.reserveConversation(
      app.platform.workingDirectory,
      savedId,
    );
    switch (reservation) {
      case saved.ConversationBusy():
        return const ConversationBusy();
      case saved.ConversationAbsent():
        return const ConversationNotFound();
      case saved.ConversationUnavailable():
        return const ConversationUnreadable();
      case saved.ConversationOpened():
        break;
    }
    if (_closing != null ||
        previous is TuiSession &&
            !previous.session.agentRepository.canSwitchModels) {
      app.releaseOpening(reservation);
      return _closing != null
          ? const ConversationSuperseded()
          : const ConversationBusy();
    }
    _current.add(const TuiOpening());
    if (await active?.dispose() is RuntimeBindingFailed) {
      app.releaseOpening(reservation);
      _current.add(
        TuiUnavailable(savedId, 'The previous session could not close.'),
      );
      return const ConversationBusy();
    }
    _attached = null;
    if (_closing != null) {
      app.releaseOpening(reservation);
      return const ConversationSuperseded();
    }
    try {
      final startup = _startup = Completer<void>();
      final next = await _openSession(
        cancelled: startup.future,
        reservation: reservation,
        loading: savedId != null,
      );
      if (_closing != null) return const ConversationSuperseded();
      if (next != null) {
        _current.add(next);
        return const ConversationLoaded();
      }
    } on Object catch (error) {
      Diagnostics.log(
        'session',
        'Could not bind session: ${error.runtimeType}',
      );
    } finally {
      _startup = null;
    }
    _current.add(TuiUnavailable(savedId, 'The conversation could not open.'));
    return const ConversationUnreadable();
  }

  Future<TuiSession?> _openSession({
    saved.ConversationOpened? reservation,
    bool loading = false,
    Future<void>? cancelled,
  }) async {
    McpConfigUseCase? mcp;
    var pending = reservation;
    AppSession? opened;
    TuiSession? graph;
    try {
      mcp = McpConfigUseCase(app.configRepository, app.configKeys.mcp);
      final launch = mcp.launch(app.hostPlatform.environment);
      pending = null;
      final session = opened = switch (await AppSession.open(
        app,
        workingDirectory: app.platform.workingDirectory,
        launch: launch,
        mode: AppSessionMode.interactive,
        cancelled: cancelled,
        reservation: reservation,
        replacement: this,
      )) {
        final AppSession session => session,
        AppSessionCancelled() => null,
        AppSessionFailed(:final reason) => throw StateError(reason),
      };
      if (session == null) return null;
      session._resources.producers.add(mcp.dispose);
      mcp.recordStartup(session.mcpStatus);
      final bound = await _compose(session, mcp, initial: reservation == null);
      if (loading) session.agentsUseCase.announceLoaded();
      _attached = session;
      return graph = bound;
    } finally {
      if (opened == null) {
        if (pending != null) app.releaseOpening(pending);
        await mcp?.dispose();
      } else if (graph == null &&
          await opened.dispose() is RuntimeBindingFailed) {
        app._pendingCleanup.add(opened._resources);
      }
    }
  }

  Future<TuiSession> _compose(
    AppSession session,
    McpConfigUseCase mcp, {
    required bool initial,
  }) async {
    final keys = app.configKeys;
    final agents = session.agentRepository;
    final controls = session._resources.producers;
    final server = BuiltInServerUseCase(
      config: app.configRepository,
      configKeys: keys.builtInServer,
      server: app.builtInServerRepository,
      providers: app.providerRepository,
      agents: agents,
      providerId: app.clients.builtInServer.id,
    );
    controls.add(server.dispose);
    final models = LocalModelsUseCase(
      library: app.localModelsRepository,
      downloads: app.downloads,
      server: app.builtInServerRepository,
      providers: app.providerRepository,
      config: app.configRepository,
      configKeys: keys.localModels,
      environmentToken: app.hostPlatform.environment['HF_TOKEN'],
      modelKey: keys.provider.model,
      providerId: app.clients.builtInServer.id,
      agents: agents,
      platform: app.platformRepository,
      clock: app.clock,
    );
    controls.add(models.dispose);
    if (initial) {
      final startup = models.start();
      final selected = keys.provider.readSettings(app.configRepository).model;
      if (selected?.providerId == app.clients.builtInServer.id) {
        await startup;
      } else {
        unawaited(startup);
      }
    }
    final provider = ProviderUseCase(
      config: app.configRepository,
      configKeys: keys.provider,
      providerRepository: app.providerRepository,
      agentRepository: agents,
      uiState: _uiState,
    );
    controls.add(provider.dispose);

    final commands = CommandsUseCase(
      contributions: [
        provider,
        server,
        app.openAiEndpointUseCase,
        app.openRouterUseCase,
        app.fireworksUseCase,
        models,
        session.toolsUseCase,
        session.agentsUseCase,
        workspace,
        session.sandboxUseCase,
        appTerminalEnvironmentUseCase,
        appUseCase,
      ],
    );
    controls.add(commands.dispose);

    return TuiSession(
      session: session,
      mcpConfigUseCase: mcp,
      providerUseCase: provider,
      commandsUseCase: commands,
    );
  }

  Future<RuntimeBinding> dispose() => _closing ??= _dispose();

  Future<RuntimeBinding> _dispose() async {
    try {
      _startup?.complete();
      await _last;
      final result = await _attached?.dispose();
      if (result is RuntimeBindingFailed || !await app.retryCleanup()) {
        _closing = null;
        return result is RuntimeBindingFailed
            ? result
            : const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
      }
      await (_workspaceClosed ??= _disposeWorkspace());
      if (await app.dispose() == AppClose.pending) {
        _closing = null;
        return const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
      }
      return const RuntimeDetached();
    } finally {
      await (_terminalRestored ??= releaseApplication(
        null,
        appTerminalEnvironmentUseCase,
      ));
    }
  }

  Future<void> _disposeWorkspace() => releaseResources({
    'session bindings': _current.close,
    'terminals': _terminals.dispose,
    'application state': appUseCase.dispose,
  });

  static Future<void> releaseApplication(
    AppContext? app,
    AppTerminalEnvironmentUseCase terminal,
  ) => releaseResources({
    if (app != null) 'application': app.dispose,
    'terminal': terminal.dispose,
    'terminal overrides': terminal.restore,
  });

  static Future<TuiContext?> open(
    AppContext app,
    AppTerminalEnvironmentUseCase appTerminalEnvironmentUseCase, {
    Future<void>? cancelled,
  }) async {
    unawaited(app._audio.prepare());
    unawaited(app.effects.prepare());
    await app.start();
    final context = TuiContext._(app, appTerminalEnvironmentUseCase);
    TuiSession? session;
    try {
      session = await context._openSession(cancelled: cancelled);
      if (session == null) return null;
      context._current.add(session);
      return context;
    } finally {
      if (session == null) await context._disposeWorkspace();
    }
  }
}
