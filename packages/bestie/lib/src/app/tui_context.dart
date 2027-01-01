part of 'app_context.dart';

@model
final class TuiContext {
  TuiContext({
    required this.builtInServerUseCase,
    required this.providerUseCase,
    required this.mcpConfigUseCase,
    required this.commandsUseCase,
    required this.appTerminalEnvironmentUseCase,
    required this.appUseCase,
    required this.mascotUseCase,
    required this.localModelsUseCase,
    required this.appInfo,
    required this.credits,
    required this.app,
    required this.session,
  });

  static Future<TuiContext> _compose(
    AppContext app,
    AppTerminalEnvironmentUseCase appTerminalEnvironmentUseCase,
    AppSession session,
    McpConfigUseCase mcp,
  ) async {
    final parameters = app.configKeys;
    final fileSystem = app.fileSystem;
    final platform = app.platform;
    final configRepository = app.configRepository;
    final providerRepository = app.providerRepository;
    final builtInServerRepository = app.builtInServerRepository;
    final clients = app.clients;
    final platformRepository = app.platformRepository;
    final clock = app.clock;
    final openAiEndpointUseCase = app.openAiEndpointUseCase;
    final openRouterUseCase = app.openRouterUseCase;
    final fireworksUseCase = app.fireworksUseCase;
    final agentRepository = session.agentRepository;
    final toolsUseCase = session.toolsUseCase;
    final agentsUseCase = session.agentsUseCase;
    final shellUseCase = session.shellUseCase;
    final sandboxUseCase = session.sandboxUseCase;
    const appInfo = AppInfo(
      version: AppMetadata.version,
      description: AppMetadata.description,
    );
    final credits = CreditsDocument(
      markdown: readCredits(fileSystem, platform),
    );
    final uiStateRepository = UiStateRepository(
      store: UiStateStore(file: platform.uiStateFile, fileSystem: fileSystem),
    );

    final builtInServerUseCase = BuiltInServerUseCase(
      config: configRepository,
      configKeys: parameters.builtInServer,
      server: builtInServerRepository,
      providers: providerRepository,
      agents: agentRepository,
      providerId: clients.builtInServer.id,
    );
    final appUseCase = AppUseCase(uiState: uiStateRepository);

    final localModelsUseCase = LocalModelsUseCase(
      library: app.localModelsRepository,
      downloads: app.downloads,
      server: builtInServerRepository,
      providers: providerRepository,
      config: configRepository,
      configKeys: parameters.localModels,
      environmentToken: app.hostPlatform.environment['HF_TOKEN'],
      modelKey: parameters.provider.model,
      providerId: clients.builtInServer.id,
      agents: agentRepository,
      platform: platformRepository,
      clock: clock,
    );

    final startup = localModelsUseCase.start();
    final selected = parameters.provider.readSettings(configRepository).model;
    if (selected?.providerId == clients.builtInServer.id) {
      await startup;
    } else {
      unawaited(startup);
    }
    final providerUseCase = ProviderUseCase(
      config: configRepository,
      configKeys: parameters.provider,
      providerRepository: providerRepository,
      agentRepository: agentRepository,
      uiState: uiStateRepository,
    );
    final mascotUseCase = MascotUseCase(
      config: configRepository,
      configKeys: parameters.mascot,
    );

    final commandsUseCase = CommandsUseCase(
      contributions: [
        providerUseCase,
        builtInServerUseCase,
        openAiEndpointUseCase,
        openRouterUseCase,
        fireworksUseCase,
        localModelsUseCase,
        toolsUseCase,
        agentsUseCase,
        shellUseCase,
        sandboxUseCase,
        appTerminalEnvironmentUseCase,
        appUseCase,
      ],
    );

    return TuiContext(
      builtInServerUseCase: builtInServerUseCase,
      mcpConfigUseCase: mcp,
      providerUseCase: providerUseCase,
      commandsUseCase: commandsUseCase,
      appTerminalEnvironmentUseCase: appTerminalEnvironmentUseCase,
      appUseCase: appUseCase,
      mascotUseCase: mascotUseCase,
      localModelsUseCase: localModelsUseCase,
      appInfo: appInfo,
      credits: credits,
      app: app,
      session: session,
    );
  }

  final BuiltInServerUseCase builtInServerUseCase;
  final ProviderUseCase providerUseCase;
  final McpConfigUseCase mcpConfigUseCase;
  final CommandsUseCase commandsUseCase;
  final AppTerminalEnvironmentUseCase appTerminalEnvironmentUseCase;
  final AppUseCase appUseCase;
  final MascotUseCase mascotUseCase;
  final LocalModelsUseCase localModelsUseCase;
  final AppInfo appInfo;
  final CreditsDocument credits;
  final AppContext app;
  final AppSession session;

  Future<void>? _stopping;
  Future<void>? _terminalRestored;
  Future<RuntimeBinding>? _closing;
  Future<RuntimeBinding> dispose() => _closing ??= _dispose();

  Future<RuntimeBinding> _dispose() async {
    try {
      await (_stopping ??= _stopControls());
      final result = await session.dispose();
      if (result is RuntimeBindingFailed) {
        _closing = null;
        return result;
      }
      await releaseResources({
        'application state': appUseCase.dispose,
        'application': app.dispose,
      });
      return result;
    } finally {
      await (_terminalRestored ??= releaseApplication(
        null,
        appTerminalEnvironmentUseCase,
      ));
    }
  }

  Future<void> _stopControls() => releaseResources({
    'agent shutdown': session.agentsUseCase.beginShutdown,
    'MCP configuration': mcpConfigUseCase.dispose,
    'commands': commandsUseCase.dispose,
    'built-in server': builtInServerUseCase.dispose,
    'provider': providerUseCase.dispose,
    'local model controls': localModelsUseCase.dispose,
  });

  /// Startup can end after taking over the terminal but before creating an app.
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
    final mcp = McpConfigUseCase(app.configRepository, app.configKeys.mcp);
    AppSession? opened;
    TuiContext? context;
    try {
      final session = opened = switch (await AppSession.open(
        app,
        workingDirectory: app.platform.workingDirectory,
        launch: mcp.launch(app.hostPlatform.environment),
        mode: AppSessionMode.interactive,
        cancelled: cancelled,
      )) {
        final AppSession session => session,
        AppSessionCancelled() => null,
        AppSessionFailed(:final reason) => throw StateError(reason),
      };
      if (session == null) return null;
      mcp.recordStartup(session.mcpStatus);
      return context = await TuiContext._compose(
        app,
        appTerminalEnvironmentUseCase,
        session,
        mcp,
      );
    } finally {
      if (context == null) {
        await releaseResources({
          'MCP configuration': mcp.dispose,
          if (opened != null) 'session': opened.dispose,
        });
      }
    }
  }
}
