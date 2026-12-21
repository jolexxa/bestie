part of 'app_context.dart';

@model
sealed class AppSessionResult {
  const AppSessionResult();
}

@model
final class AppSessionFailed extends AppSessionResult {
  const AppSessionFailed(this.reason);
  final String reason;
}

@model
final class AppSession extends AppSessionResult {
  AppSession._(
    this._release, {
    required this.agentRepository,
    required this.agentsUseCase,
    required this.sandboxUseCase,
    required this.shellUseCase,
    required this.toolsUseCase,
    required this.toolDefinitions,
    required this.workingDirectory,
  });

  final AgentRepository agentRepository;
  final AgentsUseCase agentsUseCase;
  final SandboxUseCase sandboxUseCase;
  final ShellUseCase shellUseCase;
  final ToolsUseCase toolsUseCase;
  final ToolDefinitions toolDefinitions;
  final String workingDirectory;

  final List<Future<void> Function()> _release;
  Future<void>? _closing;
  Future<void> dispose() => _closing ??= _dispose();

  Future<void> _dispose() async {
    agentsUseCase.cancel();
    await _unwind(_release);
  }

  static Future<void> _unwind(List<Future<void> Function()> release) async {
    for (final close in release.reversed) {
      try {
        await close();
      } on Object catch (error) {
        Diagnostics.log('session', 'cleanup failed: $error');
      }
    }
  }

  static Future<AppSessionResult> open(
    AppContext app, {
    required String workingDirectory,
    AgentSessionData? history,
    Future<void>? cancelled,
    List<McpServer> servers = const [],
    WriteGrantScope grantScope = WriteGrantScope.persistent,
  }) async {
    final platform = app.platform;
    final fileSystem = app.fileSystem;
    final configRepository = app.configRepository;
    final configUseCase = app.configUseCase;
    final providerRepository = app.providerRepository;
    final sandboxModel = app.sandboxModel;
    final processHostLocation = app.processHostLocation;
    final shellUserland = app.shellUserland;
    final editorPath = app.editorPath;
    final terminalHost = app.terminalHost;
    final hostPlatform = app.hostPlatform;
    final clock = app.clock;

    final parameters = app.configKeys;
    final hostEnvironment = hostPlatform.environment;
    final files = FilesDataSource(
      fileSystem: fileSystem,
      workingDirectory: workingDirectory,
    );

    final release = <Future<void> Function()>[];
    AppSession? opened;
    try {
      final responders = <McpUseCase>[];
      for (final spec in servers) {
        final client = McpStdioClient.stdio(
          spec,
          cwd: workingDirectory,
          version: AppMetadata.version,
          environment: {
            for (final key in const [
              'PATH',
              'HOME',
              'USER',
              'LANG',
              'TMPDIR',
              'TEMP',
              'TMP',
              'SystemRoot',
              'USERPROFILE',
            ])
              key: ?hostEnvironment[key],
          },
        );
        final repository = McpRepository(spec.name, client);
        release.add(repository.dispose);
        switch (await repository.connect(cancelled: cancelled)) {
          case McpConnectionFailed(:final reason):
            return AppSessionFailed('${spec.name}: $reason');
          case McpConnected():
            responders.add(McpUseCase(repository));
        }
      }
      final tools = [
        ...utilityToolDefinitions,
        ...shellToolDefinitions.definitions,
        ...sandboxToolDefinitions.definitions,
        for (final responder in responders)
          ...responder.definitions.definitions,
      ];

      // Subagents can message other agents but cannot start their own.
      final subagentToolDefinitions = ToolDefinitions([
        ...tools,
        ...subagentAgentToolDefinitions.definitions,
      ]);
      final toolDefinitions = ToolDefinitions([
        ...tools,
        ...primaryAgentToolDefinitions.definitions,
      ]);

      final names = <String>{};
      for (final tool in toolDefinitions.definitions) {
        if (!names.add(tool.name)) {
          return AppSessionFailed('Duplicate tool name: ${tool.name}');
        }
      }

      final conversationLayout = app.conversationLayout;
      final toolRecordRepository = ToolRecordRepository(
        outputs: ToolOutputStore(
          fileSystem: fileSystem,
          layout: conversationLayout,
        ),
      );

      final sandboxRepository = await app.createSandbox();
      release.add(sandboxRepository.dispose);
      final sandboxUseCase = SandboxUseCase(
        sandboxes: sandboxRepository,
        config: configRepository,
        configKeys: parameters.sandbox,
        sandboxModel: sandboxModel,
        grantScope: grantScope,
      );
      release.add(sandboxUseCase.dispose);
      final sandboxPlan = sandboxUseCase.setupSandbox(
        workingDirectory: workingDirectory,
        platform: platform,
        programRoots: [shellUserland.binDir, p.dirname(editorPath)],
      );

      final dynamicSystemPrompt = buildDynamicSystemPrompt(
        now: clock.now(),
        cwd: workingDirectory,
        platformNote: hostPlatform.isWindows && sandboxPlan is SandboxPlanned
            ? windowsSandboxNote
            : null,
      );

      final utilityToolsUseCase = buildUtilityTools(
        platform: platform,
        workingDirectory: workingDirectory,
        config: configRepository,
        configKeys: parameters.tools,
        editorPath: editorPath,
        processHost: processHostLocation,
        sandboxes: sandboxRepository,
        files: files,
      );
      release.add(utilityToolsUseCase.dispose);

      final agentRepository = AgentRepository(
        configuration: AgentConfiguration(
          compactionRatio: configRepository.resolve(
            parameters.chat.memoryCompactionRatio.global,
          ),
          maxToolCallCharacters: configRepository.resolve(
            parameters.chat.maxToolCallCharacters.global,
          ),
        ),
        toolDefinitions: toolDefinitions,
        subagentToolDefinitions: subagentToolDefinitions,
        conversationStore: app.conversationStore,
        history: history,
        layout: conversationLayout,
        workingDirectory: workingDirectory,
        subagentSystemPromptBuilder: FixedSubagentSystemPromptBuilder(
          dynamicPortion: dynamicSystemPrompt,
        ),
        compactionPromptContentBuilder:
            const BestieCompactionPromptContentBuilder(),
      );
      release.add(agentRepository.dispose);

      final agentsUseCase = AgentsUseCase(
        providerRepository: providerRepository,
        agentRepository: agentRepository,
        config: configRepository,
        configKeys: parameters.chat,
        dynamicSystemPrompt: dynamicSystemPrompt,
        paths: platform.paths,
      );
      release.add(agentsUseCase.dispose);

      final shellRepository = ShellRepository(
        host: terminalHost,
        history: ShellHistoryStore(
          fileSystem: fileSystem,
          workingDirectory: workingDirectory,
        ),
      );
      release.add(shellRepository.dispose);

      final shellEnvironment = ShellEnvironment(
        userland: shellUserland,
        hostEnvironment: hostEnvironment,
        homeDir: platform.homeDir,
        workingDirectory: workingDirectory,
      );

      final shellUseCase = ShellUseCase(
        repository: shellRepository,
        environment: shellEnvironment,
        config: configUseCase,
        configKeys: parameters.shell,
        sandboxes: sandboxRepository,
        primary: agentRepository.primary,
        layout: conversationLayout,
      );
      release.add(shellUseCase.dispose);

      final toolsUseCase = ToolsUseCase(
        agents: agentRepository,
        primary: agentRepository.primary,
        records: toolRecordRepository,
        layout: conversationLayout,
        responders: [
          utilityToolsUseCase,
          agentsUseCase,
          shellUseCase,
          sandboxUseCase,
          ...responders,
        ],
        config: configUseCase,
        configKeys: parameters.tools,
      );
      release.add(toolsUseCase.dispose);

      return opened = AppSession._(
        release,
        agentRepository: agentRepository,
        agentsUseCase: agentsUseCase,
        sandboxUseCase: sandboxUseCase,
        shellUseCase: shellUseCase,
        toolsUseCase: toolsUseCase,
        toolDefinitions: toolDefinitions,
        workingDirectory: workingDirectory,
      );
    } finally {
      if (opened == null) await _unwind(release);
    }
  }
}
