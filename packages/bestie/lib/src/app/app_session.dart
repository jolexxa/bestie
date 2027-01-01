part of 'app_context.dart';

@model
enum AppSessionMode { interactive, acp }

@model
sealed class AppSessionResult {
  const AppSessionResult();
}

@model
final class AppSessionCancelled extends AppSessionResult {
  const AppSessionCancelled();
}

@model
final class AppSessionFailed extends AppSessionResult {
  const AppSessionFailed(this.reason);
  final String reason;
}

@model
final class AppSession extends AppSessionResult {
  AppSession._(
    this._resources, {
    required this.agentRepository,
    required this.agentsUseCase,
    required this.sandboxUseCase,
    required this.shellUseCase,
    required this.toolsUseCase,
    required this.workingDirectory,
    required this.mcpStatus,
  });

  final AgentRepository agentRepository;
  final AgentsUseCase agentsUseCase;
  final SandboxUseCase sandboxUseCase;
  final ShellUseCase shellUseCase;
  final ToolsUseCase toolsUseCase;
  final String workingDirectory;
  final Map<String, McpStatus> mcpStatus;

  final _SessionResources _resources;
  saved.ConversationOpened get opening => _resources.opening;
  Future<RuntimeBinding>? _closing;
  Future<RuntimeBinding> dispose({bool retainOpening = false}) =>
      _closing ??= _dispose(retainOpening: retainOpening);

  Future<RuntimeBinding> _dispose({required bool retainOpening}) async {
    final result = await _resources.close(retainOpening: retainOpening);
    if (result is RuntimeBindingFailed) _closing = null;
    return result;
  }

  static Future<AppSessionResult> open(
    AppContext app, {
    required String workingDirectory,
    required McpLaunch launch,
    required AppSessionMode mode,
    saved.ConversationOpened? reservation,
    SessionRestored? revision,
    SessionReplacement? replacement,
    Future<void>? cancelled,
    bool allowUnsandboxedRequests = true,
    GrantScope grantScope = GrantScope.persistent,
  }) async {
    final platform = app.platform;
    final fileSystem = app.fileSystem;
    final configRepository = app.configRepository;
    final configUseCase = app.configUseCase;
    final providerRepository = app.providerRepository;
    final sandboxModel = app.sandboxModel;
    final processHostLocation = app.processHostLocation;
    final editorPath = app.editorPath;
    final hostPlatform = app.hostPlatform;
    final clock = app.clock;

    final parameters = app.configKeys;
    final hostEnvironment = hostPlatform.environment;
    final files = FilesDataSource(
      fileSystem: fileSystem,
      workingDirectory: workingDirectory,
    );

    final opening =
        reservation ?? await app.reserveConversation(workingDirectory, null);
    if (opening is! saved.ConversationOpened) {
      return const AppSessionFailed('Could not reserve a new conversation.');
    }
    final resources = _SessionResources(opening);
    final release = resources.release;
    final producers = resources.producers;
    AppSession? opened;
    try {
      final connections = McpConnections(
        (spec) => McpRepository(
          spec.name,
          BestieMcpClient.forServer(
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
          ),
        ),
      );
      release.add(connections.dispose);
      final SessionTools tools;
      final Map<String, McpStatus> report;
      switch (await connections.open(
        launch,
        mode: switch (mode) {
          AppSessionMode.interactive => McpStartupMode.interactive,
          AppSessionMode.acp => McpStartupMode.strict,
        },
        cancelled: cancelled,
      )) {
        case McpStartupCancelled():
          return const AppSessionCancelled();
        case McpStartupFailed(:final reason):
          return AppSessionFailed(reason);
        case McpStarted(tools: final catalog, :final status):
          tools = catalog;
          report = status;
      }

      final conversationLayout = app.conversationLayout;
      final toolRecordRepository = ToolRecordRepository(
        outputs: ToolOutputStore(
          fileSystem: fileSystem,
          layout: conversationLayout,
        ),
      );

      final sandboxRepository = await app.createSandbox();
      release.add(() async {
        if (await sandboxRepository.dispose() case PolicyRejected(
          :final reason,
        )) {
          Diagnostics.log('sandbox', reason);
        }
      });
      if (connections.cancelled) return const AppSessionCancelled();
      final approvals = ApprovalRepository();
      release.add(approvals.dispose);
      final sandboxUseCase = SandboxUseCase(
        approvals: approvals,
        sandboxes: sandboxRepository,
        config: configRepository,
        configKeys: parameters.sandbox,
        sandboxModel: sandboxModel,
        grantScope: grantScope,
      );
      release.add(sandboxUseCase.dispose);
      sandboxUseCase.setupSandbox(
        workingDirectory: workingDirectory,
        platform: platform,
        programRoots: app._programRoots,
      );

      final dynamicSystemPrompt = buildDynamicSystemPrompt(
        now: clock.now(),
        cwd: workingDirectory,
        platformNote: hostPlatform.isWindows ? windowsSandboxNote : null,
      );

      final workers = buildToolWorkers(
        platform: platform,
        workingDirectory: workingDirectory,
        config: configRepository,
        configKeys: parameters.tools,
        editorPath: editorPath,
        processHost: processHostLocation,
      );
      release.add(workers.close);
      final concurrency = configRepository
          .watch(parameters.tools.concurrentTools.global)
          .listen(
            (size) => workers.size = size.clamp(
              minConcurrentTools,
              maxConcurrentTools,
            ),
          );
      release.add(concurrency.cancel);
      final paths = WorkspacePaths(files: files);
      final utilityToolsUseCase = UtilityToolsUseCase(
        pool: workers,
        sandboxes: sandboxRepository,
        workspacePaths: paths,
      );

      final agentRepository = AgentRepository(
        configuration: AgentConfiguration(
          compactionRatio: configRepository.resolve(
            parameters.chat.memoryCompactionRatio.global,
          ),
          maxToolCallCharacters: configRepository.resolve(
            parameters.chat.maxToolCallCharacters.global,
          ),
        ),
        toolDefinitions: tools.primary,
        subagentToolDefinitions: tools.subagent,
        session: AgenticSession(
          store: opening.store,
          initial: revision ?? opening.restored,
        ),
        images: app.conversationImages,
        catalog: app.conversationCatalog,
        layout: conversationLayout,
        workingDirectory: workingDirectory,
        subagentSystemPromptBuilder: FixedSubagentSystemPromptBuilder(
          dynamicPortion: dynamicSystemPrompt,
        ),
        compactionPromptContentBuilder:
            const BestieCompactionPromptContentBuilder(),
      );
      resources.repository = agentRepository;

      agentRepository.bindContext(SandboxContext(sandboxRepository.status));

      final agentsUseCase = AgentsUseCase(
        replacement: replacement,
        approvals: approvals.head,
        voice: switch (mode) {
          AppSessionMode.acp => const VoiceSupport.headless(),
          AppSessionMode.interactive => VoiceSupport.interactive(
            effects: app.effects,
            speech: app.speech,
            downloads: app.downloads,
            slot: app.voiceSlot,
            prompt: voiceSystemPrompt,
            tools: tools.voice,
          ),
        },
        resumes: app.builtInServerRepository.resumes,
        workers: workers,
        workspacePaths: paths,
        sandboxes: sandboxRepository,
        providerRepository: providerRepository,
        agentRepository: agentRepository,
        config: configRepository,
        configKeys: parameters.chat,
        dynamicSystemPrompt: dynamicSystemPrompt,
        paths: platform.paths,
      );
      producers.add(agentsUseCase.dispose);
      resources.admission = agentsUseCase;

      final shellRepository = app.shellRepository(workingDirectory);
      producers.add(shellRepository.dispose);

      final shellUseCase = ShellUseCase(
        allowUnsandboxedRequests: allowUnsandboxedRequests,
        approvals: approvals,
        repository: shellRepository,
        environment: app.shellEnvironment(workingDirectory),
        config: configUseCase,
        configKeys: parameters.shell,
        sandboxes: sandboxRepository,
        outputs: agentRepository.outputs,
        layout: conversationLayout,
      );
      producers.add(shellUseCase.dispose);

      final Map<String, ToolResponder> routes;
      switch (tools.bind([
        utilityToolsUseCase,
        agentsUseCase,
        shellUseCase,
        sandboxUseCase,
      ])) {
        case ToolsBound(routes: final routesByName):
          routes = routesByName;
        case ToolBindingFailed(:final reason):
          return AppSessionFailed(reason);
      }
      final toolsUseCase = ToolsUseCase(
        server: app.builtInServerRepository,
        platform: app.platformRepository,
        agents: agentRepository,
        outputs: agentRepository.outputs,
        records: toolRecordRepository,
        layout: conversationLayout,
        responders: routes,
        config: configUseCase,
        configKeys: parameters.tools,
      );
      resources.tools = toolsUseCase;
      producers.add(toolsUseCase.dispose);

      return opened = AppSession._(
        resources,
        mcpStatus: report,
        agentRepository: agentRepository,
        agentsUseCase: agentsUseCase,
        sandboxUseCase: sandboxUseCase,
        shellUseCase: shellUseCase,
        toolsUseCase: toolsUseCase,
        workingDirectory: workingDirectory,
      );
    } finally {
      if (opened == null && await resources.close() is RuntimeBindingFailed) {
        app._pendingCleanup.add(resources);
      }
    }
  }
}

/// Retains each obligation until its producer acknowledges release. A retry
/// resumes at the unfinished operation, also for a partially started session.
final class _SessionResources {
  _SessionResources(this.opening);

  final saved.ConversationOpened opening;
  final producers = <Future<void> Function()>[];
  final release = <Future<void> Function()>[];
  AgentRepository? repository;
  AgentsUseCase? admission;
  ToolsUseCase? tools;

  Future<RuntimeBinding> close({bool retainOpening = false}) async {
    try {
      repository?.freeze();
      tools?.freeze();
      final agents = admission;
      if (agents != null) {
        await agents.beginShutdown();
        agents.cancel();
        admission = null;
      }
      final host = tools;
      if (host != null) {
        final owner = repository!;
        if (owner.needsSave.value) await owner.retrySave();
        final drained = await Rx.merge<JobDrain>([
          host.drain().asStream(),
          owner.needsSave
              .where((blocked) => blocked)
              .map(
                (_) => JobsUnresolved(host.unresolved),
              ),
        ]).first;
        if (drained case JobsUnresolved(:final calls)) {
          return RuntimeBindingFailed(
            AgentRuntimeRejectionReason.busy,
            unresolvedJobs: calls,
          );
        }
        tools = null;
      }
      await _drain(producers);
      final result = await repository?.dispose();
      if (result is RuntimeBindingFailed) return result;
      repository = null;
      await _drain(release);
      if (!retainOpening && opening.close() is saved.ConversationCloseFailed) {
        return const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
      }
      return const RuntimeDetached();
    } on Object catch (error) {
      Diagnostics.log('session', 'cleanup failed: ${error.runtimeType}');
      return const RuntimeBindingFailed(AgentRuntimeRejectionReason.busy);
    }
  }

  static Future<void> _drain(List<Future<void> Function()> stack) async {
    while (stack.isNotEmpty) {
      await stack.last();
      stack.removeLast();
    }
  }
}
