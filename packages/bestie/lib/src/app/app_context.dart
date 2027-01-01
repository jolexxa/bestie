import 'dart:async';
import 'dart:ffi';
import 'dart:io' show pid;

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart'
    show AgentRuntimeRejectionReason, DisposeRuntimeFailed;
import 'package:agentic_session/agentic_session.dart'
    show AgenticSession, SessionIdentity, SessionRestored;
import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:agents_use_case/agents_use_case.dart';
import 'package:app_terminal_environment_use_case/app_terminal_environment_use_case.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:audio_runtime/audio_runtime.dart';
import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie/src/app/assets/credits_loader.dart';
import 'package:bestie/src/app/models/app_metadata.dart';
import 'package:bestie/src/app/prompts/compaction_prompt_content_builder.dart';
import 'package:bestie/src/app/prompts/dynamic_system_prompt.dart';
import 'package:bestie/src/app/prompts/primary_system_prompt.dart';
import 'package:bestie/src/app/prompts/sandbox_notification.dart';
import 'package:bestie/src/app/prompts/subagent_system_prompt_builder.dart';
import 'package:bestie/src/app/prompts/voice_system_prompt.dart';
import 'package:bestie/src/app/provider_session_use_case.dart';
import 'package:bestie/src/app/providers.dart';
import 'package:bestie/src/app/tools/mcp_connections.dart';
import 'package:bestie/src/app/tools/process_host_builder.dart';
import 'package:bestie/src/app/tools/session_tools.dart';
import 'package:bestie/src/app/tools/toolbox_builder.dart';
import 'package:bestie_config/bestie_config.dart';
import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:bestie_platform_linux/bestie_platform_linux.dart';
import 'package:bestie_platform_macos/bestie_platform_macos.dart';
import 'package:bestie_platform_windows/bestie_platform_windows.dart';
import 'package:bestie_posix/bestie_posix.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:clock/clock.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart' as saved;
import 'package:diagnostics/diagnostics.dart';
import 'package:file/file.dart' show FileSystem;
import 'package:file_hash_data_source/file_hash_data_source.dart';
import 'package:files_data_source/files_data_source.dart';
import 'package:fireworks_repository/fireworks_repository.dart';
import 'package:fireworks_use_case/fireworks_use_case.dart';
import 'package:fs_tools/fs_tools.dart';
import 'package:http/http.dart' as http;
import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/local_models_use_case.dart';
import 'package:local_server_protocol/local_server_protocol.dart'
    show ModelIndex;
import 'package:mascot_use_case/mascot_use_case.dart';
import 'package:mcp_client/mcp_client.dart';
import 'package:mcp_repository/mcp_repository.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:openai_endpoint_repository/openai_endpoint_repository.dart';
import 'package:openai_endpoint_use_case/openai_endpoint_use_case.dart';
import 'package:openrouter_repository/openrouter_repository.dart';
import 'package:openrouter_use_case/openrouter_use_case.dart';
import 'package:path/path.dart' as p;
import 'package:platform/platform.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:posix_dart/posix_dart.dart' show posixFileIdentity;
import 'package:process_host/process_host.dart';
import 'package:provider_models_store/provider_models_store.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_linux/sandbox_linux.dart';
import 'package:sandbox_macos/sandbox_macos.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:shell_history_store/shell_history_store.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:sound_effects_client/sound_effects_client.dart';
import 'package:sound_effects_repository/sound_effects_repository.dart';
import 'package:speech_client/speech_client.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:speech_runtime/speech_runtime.dart';
import 'package:tool_output_store/tool_output_store.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_record_repository/tool_record_repository.dart';
import 'package:tools_use_case/tools_use_case.dart';
import 'package:ui_state_repository/ui_state_repository.dart';
import 'package:ui_state_store/ui_state_store.dart';
import 'package:uuid/uuid.dart';
import 'package:win32_dart/win32_dart.dart'
    show
        Capabilities,
        SidSucceeded,
        bestieReadCapabilityName,
        win32,
        windowsFileIdentity;

part 'app_session.dart';
part 'session_transitions.dart';
part 'tui_context.dart';

/// Cleanup runs in dependency order. A failed release must neither skip the
/// remaining resources nor replace the error that caused shutdown.
Future<void> releaseResources(
  Map<String, FutureOr<void> Function()> resources,
) async {
  for (final resource in resources.entries) {
    try {
      await resource.value();
    } on Object catch (error, stack) {
      Diagnostics.log(
        'shutdown',
        '${resource.key} cleanup failed: ${error.runtimeType}\n$stack',
      );
    }
  }
}

@model
enum AppClose { closed, pending }

@model
final class AppContext {
  AppContext({
    required this.platform,
    required this.platformRepository,
    required this.terminalHost,
    required this.shellUserland,
    required this.httpClient,
    required this.builtInServerRepository,
    required this.localModelsRepository,
    required LocalAudioRuntime audio,
    required this.effects,
    required this.speech,
    required this.downloads,
    required this.providerRepository,
    required this.userlandRepository,
    required this.configUseCase,
    required this.openAiEndpointUseCase,
    required this.openRouterUseCase,
    required this.fireworksUseCase,
    required this.configKeys,
    required this.configLayout,
    required this.configRepository,
    required this.hostPlatform,
    required this.fileSystem,
    required this.processHostLocation,
    required this.editorPath,
    required this.sandboxModel,
    required this.bundled,
    required this.clock,
    required this.clients,
    saved.ConversationCatalog? conversationCatalog,
  }) : _audio = audio,
       conversationCatalog =
           conversationCatalog ??
           saved.ConversationCatalog(
             directory: platform.conversationsDir,
             fileSystem: fileSystem,
           );

  final OSPlatform platform;

  late final conversationLayout = ConversationLayout(
    conversationsDir: platform.conversationsDir,
    path: fileSystem.path,
  );
  final saved.ConversationCatalog conversationCatalog;
  late final conversationImages = saved.ConversationImages(
    layout: conversationLayout,
    fileSystem: fileSystem,
  );

  final _pendingCleanup = <_SessionResources>{};
  final _failedCloses = <saved.ConversationCloseFailed>{};

  Future<bool> retryCleanup() async {
    for (final resources in _pendingCleanup.toList()) {
      if (await resources.close() is RuntimeBindingFailed) return false;
      _pendingCleanup.remove(resources);
    }
    for (final failed in _failedCloses.toList()) {
      if (failed.retry() is saved.ConversationCloseFailed) return false;
      _failedCloses.remove(failed);
    }
    return true;
  }

  void releaseOpening(saved.ConversationOpened opening) {
    if (opening.close() case final saved.ConversationCloseFailed failure) {
      _failedCloses.add(failure);
    }
  }

  Future<saved.OpenConversationResult> reserveConversation(
    String directory,
    String? id,
  ) async {
    if (!await retryCleanup()) return const saved.ConversationBusy();
    final result = id != null
        ? await conversationCatalog.open(id)
        : await conversationCatalog.create(
            SessionIdentity(
              id: const Uuid().v7(),
              workingDirectory: directory,
              createdAt: clock.now(),
            ),
            primaryId: primaryAgentSessionId,
            revisionId: const Uuid().v7(),
          );
    if (result case saved.ConversationUnavailable(cleanup: final failure?)) {
      _failedCloses.add(failure);
    }
    return result;
  }

  ShellRepository shellRepository(String directory) => ShellRepository(
    host: terminalHost,
    history: ShellHistoryStore(
      fileSystem: fileSystem,
      workingDirectory: directory,
    ),
  );

  ShellEnvironment shellEnvironment(String directory) => ShellEnvironment(
    userland: shellUserland,
    hostEnvironment: hostPlatform.environment,
    homeDir: platform.homeDir,
    workingDirectory: directory,
  );

  final OSPlatformRepository platformRepository;
  final TerminalHost terminalHost;
  final ShellUserland shellUserland;
  final http.Client httpClient;
  final BuiltInServerRepository builtInServerRepository;
  final LocalModelsRepository localModelsRepository;
  final LocalAudioRuntime _audio;
  final SoundEffectsRepository effects;
  final SpeechRepository speech;
  final AssetDownloadRepository downloads;
  final voiceSlot = VoiceCallSlot();
  final ProviderRepository providerRepository;
  final ShellUserlandRepository userlandRepository;
  final ConfigUseCase configUseCase;
  final OpenAiEndpointUseCase openAiEndpointUseCase;
  final OpenRouterUseCase openRouterUseCase;
  final FireworksUseCase fireworksUseCase;
  final BestieConfigKeys configKeys;
  final ConfigLayout configLayout;
  final ConfigRepository configRepository;
  final Platform hostPlatform;
  final FileSystem fileSystem;
  final ProcessHostLocation processHostLocation;
  final String editorPath;
  final SandboxPlatformModel sandboxModel;
  List<String> get _programRoots => [
    shellUserland.binDir,
    p.dirname(editorPath),
  ];
  final bool bundled;
  final Clock clock;
  final BestieProviderClients clients;

  /// Perform the app's initialization steps.
  Future<void> start() async {
    final provisioned = await userlandRepository.ensureProvisioned(
      shellUserland,
    );
    if (provisioned is ProvisionFailed) {
      Diagnostics.log('shell-userland', provisioned.reason);
    }
  }

  late final providerSession = ProviderSessionUseCase(
    config: configRepository,
    keys: configKeys.provider,
    library: localModelsRepository,
    localProviderId: clients.builtInServer.id,
    serverKeys: configKeys.builtInServer,
    providers: providerRepository,
    server: builtInServerRepository,
  );

  Future<SandboxRepository> createSandbox() async {
    if (hostPlatform.isLinux) {
      final location = processHostLocation as PosixProcessHostLocation;
      return SandboxRepository(
        SandboxLinux(
          fileSystem: fileSystem,
          kernelProbe: RealKernelProbe(
            fileSystem: fileSystem,
            spawnerBinaryPath: location.spawnerBinaryPath,
          ),
        ),
        targets: const SandboxTargets(posixFileIdentity),
      );
    }
    if (hostPlatform.isMacOS) {
      return SandboxRepository(
        SandboxMacos(fileSystem: fileSystem),
        targets: const SandboxTargets(posixFileIdentity),
      );
    }
    // The confined shell reads through a broad-access capability SID; without
    // it the sandbox could confine but never grant reads, so fail fast rather
    // than spin up a worker for a sandbox that cannot do its job.
    final capabilitySid = _capabilitySidOf(bestieReadCapabilityName);
    if (capabilitySid == null) {
      throw StateError(
        'could not derive the bestie read-capability SID; the Windows '
        'sandbox cannot grant broad read access without it',
      );
    }

    final readPolicy = sandboxModel.sharedReads(platform.paths, _programRoots);
    final worker = switch (await Win32SandboxWorker.spawn()) {
      SandboxWorkerCreateSucceeded(:final worker) => worker,
      SandboxWorkerCreateFailed(:final message) => throw StateError(
        'sandbox worker isolate failed to spawn: $message',
      ),
    };
    return SandboxRepositoryForWindows(
      targets: const SandboxTargets(windowsFileIdentity),
      sandboxBackend: SandboxWindows(
        worker,
        bestieReadCapabilitySid: capabilitySid,
        parentSid: _capabilitySidOf(parentCapabilityName),
        // From source, the helper is the Dart VM re-running this script.
        helperExecutable: hostPlatform.resolvedExecutable,
        helperArguments: bundled
            ? const []
            : ['run', hostPlatform.script.toFilePath()],
      ),
      locks: SandboxLocks(fileSystem.file('${platform.sandboxesFile}.lock')),
      store: SandboxGrantStore(
        file: platform.sandboxesFile,
        fileSystem: fileSystem,
      ),
      bestieReadCapabilitySid: capabilitySid,
      readPolicy: readPolicy,
    );
  }

  Future<AppClose>? _closing;
  Future<AppClose> dispose({bool leaveSharedModelRunning = false}) =>
      _closing ??= _dispose(leaveSharedModelRunning: leaveSharedModelRunning);

  Future<AppClose> _dispose({required bool leaveSharedModelRunning}) async {
    if (!await retryCleanup()) {
      _closing = null;
      return AppClose.pending;
    }
    final provider = await providerSession.dispose(
      leaveSharedModelRunning: leaveSharedModelRunning,
    );
    if (provider case DisposeRuntimeFailed(:final message)) {
      _closing = null;
      Diagnostics.log('shutdown', message);
      return AppClose.pending;
    }
    await releaseResources({
      'OpenAI endpoints': openAiEndpointUseCase.dispose,
      'OpenRouter': openRouterUseCase.dispose,
      'Fireworks': fireworksUseCase.dispose,
      'local models': localModelsRepository.dispose,
      'speech': speech.dispose,
      'sound effects': effects.dispose,
      'audio': _audio.dispose,
      'downloads': downloads.dispose,
      'HTTP client': httpClient.close,
      'configuration': configUseCase.dispose,
    });
    return AppClose.closed;
  }

  static Future<AppContext> initialize({
    required Platform hostPlatform,
    required FileSystem fileSystem,
    required Abi abi,
    required bool bundled,
    required OSPlatformRepository platformRepository,
    bool readOnly = false,
    saved.ConversationCatalog? conversationCatalog,
    Clock clock = const Clock(),
  }) async {
    final platform = platformRepository.platform;
    final hostEnvironment = hostPlatform.environment;

    // Platform-specific services beyond the repository: the process host and
    // the terminal it spawns, the confined shell's userland, the editor
    // behind the `edit` tool, and the sandbox.
    final ProcessHostLocation processHostLocation;
    final ShellUserland shellUserland;
    final String editorPath;
    final AudioPaths audioPaths;
    final SpeechPaths speechPaths;
    final SandboxPlatformModel sandboxModel;
    final ExecutableLinkDataSource linkDataSource;
    if (hostPlatform.isMacOS) {
      final dataSource = MacOSPlatformDataSource(
        platform: hostPlatform,
        fileSystem: fileSystem,
        abi: abi,
        bundled: bundled,
        assets: macOSAppAssets,
      );
      processHostLocation = PosixProcessHostLocation(
        spawnerBinaryPath: dataSource.resolveSpawnerPath(),
      );
      shellUserland = dataSource.resolveShellUserland();
      editorPath = dataSource.resolveEditorPath();
      audioPaths = dataSource.resolveAudioPaths();
      speechPaths = dataSource.resolveSpeechPaths();
      sandboxModel = SandboxPlatformModel.posix;
      linkDataSource = PosixExecutableLinkDataSource(fileSystem: fileSystem);
    } else if (hostPlatform.isLinux) {
      final dataSource = LinuxPlatformDataSource(
        platform: hostPlatform,
        fileSystem: fileSystem,
        abi: abi,
        bundled: bundled,
        assets: linuxAppAssets,
      );
      processHostLocation = PosixProcessHostLocation(
        spawnerBinaryPath: dataSource.resolveSpawnerPath(),
      );
      shellUserland = dataSource.resolveShellUserland();
      editorPath = dataSource.resolveEditorPath();
      audioPaths = dataSource.resolveAudioPaths();
      speechPaths = dataSource.resolveSpeechPaths();
      sandboxModel = SandboxPlatformModel.linux;
      linkDataSource = PosixExecutableLinkDataSource(fileSystem: fileSystem);
    } else if (hostPlatform.isWindows) {
      final dataSource = WindowsPlatformDataSource(
        platform: hostPlatform,
        fileSystem: fileSystem,
        abi: abi,
        bundled: bundled,
        assets: windowsAppAssets,
      );
      processHostLocation = WindowsProcessHostLocation(
        conptyLibraryPath: dataSource.resolveConsoleHost().libraryPath,
      );
      shellUserland = dataSource.resolveShellUserland();
      editorPath = dataSource.resolveEditorPath();
      audioPaths = dataSource.resolveAudioPaths();
      speechPaths = dataSource.resolveSpeechPaths();

      sandboxModel = SandboxPlatformModel.windows;
      linkDataSource = WindowsExecutableLinkDataSource();
    } else {
      throw UnsupportedError(
        'Unsupported platform: ${hostPlatform.operatingSystem}',
      );
    }

    final processHost = buildProcessHost(processHostLocation);
    final terminalHost = ProcessHostTerminalHost(processHost);
    final processRunner = ProcessRunner(
      host: processHost,
      environment: hostEnvironment,
    );
    final userlandRepository = ShellUserlandRepository(
      linkDataSource: linkDataSource,
      fileSystem: fileSystem,
      processRunner: processRunner,
    );

    final configDataSource = ConfigDataSource(
      configFile: platform.configFile,
      readOnly: readOnly,
    );
    final loaded = configDataSource.load();
    if (loaded is ConfigRecovered) {
      Diagnostics.log(
        'config',
        'recovered from a corrupt config; backup at ${loaded.backupPath}',
      );
    }
    final httpClient = http.Client();
    final configSchema = buildConfigSchema(
      hasEnvironmentToken:
          hostEnvironment['HF_TOKEN']?.trim().isNotEmpty ?? false,
      defaultSystemPrompt: primarySystemPrompt,
      defaultTheme: appThemeDefault.name,
      availableThemes: appThemes.keys.toList(),
    );
    final parameters = configSchema.keys;
    final configLayout = configSchema.layout;
    final configRepository = ConfigRepository(
      dataSource: configDataSource,
      retiredPaths: const [
        ['app', 'sandboxFailClosed'],
      ],
    );
    if (!readOnly) {
      configRepository.commit(
        openAiEndpointMigration(
          config: configRepository,
          endpoints: parameters.provider.endpoints,
        ),
      );
    }
    final configUseCase = ConfigUseCase(configRepository);

    final audio = LocalAudioRuntime(audioPaths.miniaudio);
    final settings = parameters.app.soundEffects.global;
    final effects = SoundEffectsRepository(
      SoundEffectsClient(output: audio, directory: audioPaths.sounds),
      enabled: configRepository.resolve(settings),
      changes: configRepository.watch(settings),
    );
    final speech = SpeechRepository(
      SpeechClient(
        runtime: LocalSpeechRuntime(audio: audio),
        libraries: SpeechLibraries(
          webrtc: speechPaths.webrtc,
          nemo: speechPaths.nemo,
          ptts: speechPaths.ptts,
        ),
      ),
    );
    final downloads = AssetDownloadRepository(
      modelsDir: platform.modelsDir,
      speechDir: p.join(platform.bestieDir, 'speech'),
      speechAssetsDir: speechPaths.pack,
      diskSpace: platformRepository.diskSpaceDataSource,
      downloader: ModelDownloader(clock: clock),
      hashes: FileHashDataSource(
        coreutils: fileSystem.path.join(
          shellUserland.binDir,
          shellUserland.executables.multicallName,
        ),
        fileSystem: fileSystem,
        runner: processRunner,
      ),
      ledgerStore: DownloadLedgerStore(
        path: p.join(platform.modelsDir, DownloadLedger.fileName),
        fileSystem: fileSystem,
      ),
      fileSystem: fileSystem,
      clock: clock,
    );
    final localModelsRepository = LocalModelsRepository(
      modelsDir: platform.modelsDir,
      hub: HubClient(client: httpClient),
      downloads: downloads.models,
      indexStore: ModelIndexStore(
        path: p.join(platform.modelsDir, ModelIndex.fileName),
        fileSystem: fileSystem,
      ),
      preferences: configRepository.resolve(
        parameters.localModels.preferences.global,
      ),
      folders: configRepository.resolve(
        parameters.localModels.paths.global,
      ),
      fileSystem: fileSystem,
    );
    final clients = BestieProviderClients(
      builtInServer: BuiltInServerClient(
        fileSystem: fileSystem,
        lockFile: platform.serverLockFile,
        publications: localModelsRepository.publications,
        indexFile: p.join(platform.modelsDir, ModelIndex.fileName),
        launch: BuiltInServerLaunch(
          command: platform.serverExecutable,
          bestieDir: platform.bestieDir,
          logFile: platform.serverLogFile,
        ),
        pid: pid,
        spawner: SupervisedServerSpawner(
          host: processHost,
          environment: Map.of(hostEnvironment)
            ..removeWhere(
              (key, _) => key.toUpperCase() == 'MTMD_DEBUG_EMBEDDINGS',
            ),
        ),
        clock: clock,
      ),
      httpClient: httpClient,
      clock: clock,
    );

    final builtInServerRepository = BuiltInServerRepository(
      client: clients.builtInServer,
      publications: localModelsRepository.publications,
    );
    final openAiEndpointRepository = OpenAiEndpointRepository(
      client: clients.openAiEndpoint,
    );
    final openRouterRepository = OpenRouterRepository(
      client: clients.openRouter,
    );
    final fireworksRepository = FireworksRepository(
      client: clients.fireworks,
    );
    final providerRepository = ProviderRepository(
      clients: clients.all,
      modelsStore: ProviderModelsStore(dir: platform.providerDir),
      clock: clock,
      httpClient: httpClient,
    );

    final openAiEndpointUseCase = OpenAiEndpointUseCase(
      config: configRepository,
      configKeys: parameters.openAiEndpoint,
      repository: openAiEndpointRepository,
    );
    final openRouterUseCase = OpenRouterUseCase(
      config: configRepository,
      configKeys: parameters.openRouter,
      repository: openRouterRepository,
    );
    final fireworksUseCase = FireworksUseCase(
      config: configRepository,
      configKeys: parameters.fireworks,
      repository: fireworksRepository,
    );

    return AppContext(
      platform: platform,
      platformRepository: platformRepository,
      terminalHost: terminalHost,
      shellUserland: shellUserland,
      httpClient: httpClient,
      builtInServerRepository: builtInServerRepository,
      localModelsRepository: localModelsRepository,
      audio: audio,
      effects: effects,
      speech: speech,
      downloads: downloads,
      providerRepository: providerRepository,
      userlandRepository: userlandRepository,
      configUseCase: configUseCase,
      openAiEndpointUseCase: openAiEndpointUseCase,
      openRouterUseCase: openRouterUseCase,
      fireworksUseCase: fireworksUseCase,
      configKeys: parameters,
      configLayout: configLayout,
      configRepository: configRepository,
      hostPlatform: hostPlatform,
      fileSystem: fileSystem,
      processHostLocation: processHostLocation,
      editorPath: editorPath,
      sandboxModel: sandboxModel,
      bundled: bundled,
      clock: clock,
      clients: clients,
      conversationCatalog: conversationCatalog,
    );
  }
}

/// The SID Windows derives for the capability [name], or null when it cannot.
String? _capabilitySidOf(String name) {
  final derived = Capabilities(win32).sidFor(name);
  if (derived is! SidSucceeded) return null;
  try {
    return derived.sid.asString();
  } finally {
    derived.sid.close();
  }
}
