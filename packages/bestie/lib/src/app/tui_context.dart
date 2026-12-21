part of 'app_context.dart';

@model
final class TuiContext {
  TuiContext({
    required this.localModelsRepository,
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

  factory TuiContext._compose(
    AppContext app,
    AppTerminalEnvironmentUseCase appTerminalEnvironmentUseCase,
    AppSession session,
    McpConfigUseCase mcp,
  ) {
    final parameters = app.configKeys;
    final fileSystem = app.fileSystem;
    final platform = app.platform;
    final configRepository = app.configRepository;
    final providerRepository = app.providerRepository;
    final builtInServerRepository = app.builtInServerRepository;
    final clients = app.clients;
    final httpClient = app.httpClient;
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

    final providerUseCase = ProviderUseCase(
      config: configRepository,
      configKeys: parameters.provider,
      providerRepository: providerRepository,
      agentRepository: agentRepository,
      uiState: uiStateRepository,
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

    final localModelsRepository = LocalModelsRepository(
      modelsDir: platform.modelsDir,
      hub: HubClient(client: httpClient),
      downloader: ModelDownloader(clock: clock),
      indexStore: ModelIndexStore(
        path: p.join(platform.modelsDir, ModelIndex.fileName),
        fileSystem: fileSystem,
      ),
      ledgerStore: DownloadLedgerStore(
        path: p.join(platform.modelsDir, DownloadLedger.fileName),
        fileSystem: fileSystem,
      ),
      folders: configRepository.resolve(
        parameters.localModels.paths.global,
      ),
      fileSystem: fileSystem,
      clock: clock,
    );
    final localModelsUseCase = LocalModelsUseCase(
      library: localModelsRepository,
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

    unawaited(localModelsUseCase.start());
    return TuiContext(
      localModelsRepository: localModelsRepository,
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

  final LocalModelsRepository localModelsRepository;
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

  Future<void> dispose() async {
    await mcpConfigUseCase.dispose();
    await commandsUseCase.dispose();
    await builtInServerUseCase.dispose();
    await providerUseCase.dispose();
    await localModelsUseCase.dispose();
    await session.dispose();
    await localModelsRepository.dispose();
    await appUseCase.dispose();
    await app.dispose();
    await appTerminalEnvironmentUseCase.dispose();
    await appTerminalEnvironmentUseCase.restore();
  }

  static Future<TuiContext?> open(
    AppContext app,
    AppTerminalEnvironmentUseCase appTerminalEnvironmentUseCase, {
    Future<void>? cancelled,
  }) async {
    await app.start();
    final mcp = McpConfigUseCase(app.configRepository, app.configKeys.mcp);
    AppSession? opened;
    try {
      final session = opened = switch (await AppSession.open(
        app,
        workingDirectory: app.platform.workingDirectory,
        launch: mcp.launch(app.hostPlatform.environment),
        mode: McpStartupMode.interactive,
        cancelled: cancelled,
      )) {
        final AppSession session => session,
        AppSessionCancelled() => null,
        AppSessionFailed(:final reason) => throw StateError(reason),
      };
      if (session == null) {
        await mcp.dispose();
        return null;
      }
      mcp.recordStartup(session.mcpStatus);
      return TuiContext._compose(
        app,
        appTerminalEnvironmentUseCase,
        session,
        mcp,
      );
    } on Object {
      await mcp.dispose();
      await opened?.dispose();
      rethrow;
    }
  }
}
