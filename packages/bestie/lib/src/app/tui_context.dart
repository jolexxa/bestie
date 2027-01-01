part of 'app_context.dart';

@model
sealed class TuiSessionState {
  const TuiSessionState();
}

@model
final class TuiOpening extends TuiSessionState {
  const TuiOpening();
}

enum _Handoff { ready, busy, failed, cancelled }

sealed class _Replaceable extends TuiSessionState {
  const _Replaceable();

  bool _shows(String? savedId) => false;

  Future<_Handoff> _yield(AppContext app, Sink<TuiSessionState> states);
}

@model
final class TuiUnavailable extends _Replaceable {
  const TuiUnavailable(this.savedId, this.reason);

  final String? savedId;
  final String reason;

  @override
  Future<_Handoff> _yield(AppContext app, Sink<TuiSessionState> states) async {
    states.add(const TuiOpening());
    return _Handoff.ready;
  }
}

@model
final class TuiSession extends _Replaceable {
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

  @override
  bool _shows(String? savedId) =>
      savedId == session.agentRepository.conversationId;

  @override
  Future<_Handoff> _yield(AppContext app, Sink<TuiSessionState> states) async {
    if (!session.agentRepository.canSwitchModels) return _Handoff.busy;
    states.add(const TuiOpening());
    final result = await session.dispose();
    return result is RuntimeBindingFailed ? _Handoff.failed : _Handoff.ready;
  }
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
  final _transitions = SessionTransitions();
  Future<void>? _workspaceClosed;
  Future<void>? _terminalRestored;
  Future<RuntimeBinding>? _closing;

  @override
  Future<LoadConversationResult> load(String openId, String savedId) =>
      _replaceCurrent(openId, savedId);

  @override
  Future<LoadConversationResult> clear(String openId) =>
      _replaceCurrent(openId, null);

  Future<LoadConversationResult> _replaceCurrent(
    String openId,
    String? savedId,
  ) {
    final view = _current.value;
    if (view is! TuiSession || view.openId != openId) {
      return Future.value(const ConversationSuperseded());
    }
    return _transitions.run(() => _replace(view, savedId));
  }

  Future<LoadConversationResult> retry(TuiUnavailable failure) =>
      _transitions.run(() => _replace(failure, failure.savedId));

  Future<LoadConversationResult> _replace(
    _Replaceable previous,
    String? savedId,
  ) async {
    if (_transitions.stopping || !identical(previous, _current.value)) {
      return const ConversationSuperseded();
    }
    if (previous._shows(savedId)) {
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
    final handoff = _transitions.stopping
        ? _Handoff.cancelled
        : await previous._yield(app, _current.sink);
    switch (handoff) {
      case _Handoff.ready when !_transitions.stopping:
        return _bind(reservation, savedId);
      case _Handoff.failed:
        _current.add(
          TuiUnavailable(savedId, 'The previous session could not close.'),
        );
      case _Handoff.ready || _Handoff.cancelled || _Handoff.busy:
        break;
    }
    app.releaseOpening(reservation);
    if (_transitions.stopping) return const ConversationSuperseded();
    return const ConversationBusy();
  }

  Future<LoadConversationResult> _bind(
    saved.ConversationOpened reservation,
    String? savedId,
  ) async {
    try {
      final next = await _openSession(
        cancelled: _transitions.cancelled,
        reservation: reservation,
      );
      if (_transitions.stopping) {
        await next?.session.dispose();
        return const ConversationSuperseded();
      }
      if (next != null) {
        if (savedId != null) next.session.agentsUseCase.announceLoaded();
        _current.add(next);
        return const ConversationLoaded();
      }
    } on Object catch (error) {
      Diagnostics.log(
        'session',
        'Could not bind session: ${error.runtimeType}',
      );
    }
    _current.add(TuiUnavailable(savedId, 'The conversation could not open.'));
    return const ConversationUnreadable();
  }

  Future<TuiSession?> _openSession({
    saved.ConversationOpened? reservation,
    Future<void>? cancelled,
  }) async {
    final directory = app.platform.workingDirectory;
    final opening =
        reservation ?? await app.reserveConversation(directory, null);
    if (opening is! saved.ConversationOpened) {
      throw StateError('Could not reserve a new conversation.');
    }
    final resources = _SessionResources(opening, app._retirements);
    final McpConfigUseCase mcp;
    final McpLaunch launch;
    try {
      mcp = McpConfigUseCase(app.configRepository, app.configKeys.mcp);
      resources.producers.add(mcp.dispose);
      launch = mcp.launch(app.hostPlatform.environment);
    } on Object {
      await resources.close();
      rethrow;
    }
    final result = await AppSession._start(
      app,
      resources,
      workingDirectory: directory,
      launch: launch,
      mode: AppSessionMode.interactive,
      cancelled: cancelled,
      revision: opening.restored,
      replacement: this,
    );
    switch (result) {
      case AppSessionCancelled():
        return null;
      case AppSessionFailed(:final reason):
        throw StateError(reason);
      case final AppSession session:
        try {
          mcp.recordStartup(session.mcpStatus);
          return await _compose(session, mcp, initial: reservation == null);
        } on Object {
          await session.dispose();
          rethrow;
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

  Future<RuntimeBinding> dispose() => _closing ??= _dispose().then((result) {
    if (result is RuntimeBindingFailed) _closing = null;
    return result;
  });

  Future<RuntimeBinding> _dispose() async {
    const pending = RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
    try {
      _transitions.stop();
      await _transitions.settled;
      final result = switch (_current.value) {
        TuiSession(:final session) => await session.dispose(),
        TuiOpening() || TuiUnavailable() => const RuntimeDetached(),
      };
      if (result is RuntimeBindingFailed) return result;
      if (!await app.retryCleanup()) return pending;
      await (_workspaceClosed ??= _disposeWorkspace());
      return switch (await app.dispose()) {
        AppClose.closed => const RuntimeDetached(),
        AppClose.pending => pending,
      };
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
