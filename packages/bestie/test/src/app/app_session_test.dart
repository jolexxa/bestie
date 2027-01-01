import 'dart:async';
import 'dart:ffi';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:app_terminal_environment_use_case/app_terminal_environment_use_case.dart';
import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:audio_runtime/audio_runtime.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/assets/credits_loader.dart';
import 'package:bestie/src/app/prompts/subagent_system_prompt_builder.dart';
import 'package:bestie/src/commands/acp/acp_host.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:built_in_server_repository/built_in_server_repository.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:file/memory.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_server_protocol/local_server_protocol.dart'
    show ModelIndex;
import 'package:mcp_client/mcp_client.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:platform/platform.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sound_effects_repository/sound_effects_repository.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';

class _Providers extends Mock implements ProviderRepository {}

class _Runtime extends Mock implements AgentRuntime {}

class _Agent extends Mock implements Agent {}

class _Downloads extends Mock implements AssetDownloadRepository {}

class _Effects extends Mock implements SoundEffectsRepository {}

class _Speech extends Mock implements SpeechRepository {}

class _Library extends Mock implements LocalModelsRepository {}

class _Terminal extends Mock implements AppTerminalEnvironmentUseCase {}

class _Server extends Mock implements BuiltInServerRepository {}

class _DiskSpace extends Mock implements DiskSpaceDataSource {}

class _Platform extends Mock implements OSPlatformRepository {}

void main() {
  late MemoryFileSystem files;
  late _Platform platform;
  late LocalAudioRuntime audio;
  late Future<void> audioStartup;
  late int audioStarts;
  setUp(() {
    audioStartup = Future<void>.value();
    audioStarts = 0;
    audio = LocalAudioRuntime(
      'unused',
      spawn: ({required commandHandler, debugName}) async {
        audioStarts++;
        await audioStartup;
        return const IsolateSpawnFailed(message: 'offline', stackTrace: '');
      },
    );
    files = MemoryFileSystem();
    for (final path in [
      'spawner',
      'bestie_edit',
    ]) {
      files.file('/app/lib/$path').createSync(recursive: true);
    }
    files.directory('/app/lib/shell/bin').createSync(recursive: true);
    files.directory('/work').createSync();
    platform = _Platform();
    when(() => platform.diskSpaceDataSource).thenReturn(_DiskSpace());
    when(() => platform.platform).thenReturn(
      LinuxPlatform(
        architecture: OSArchitecture.linuxX64,
        homeDir: '/home/test',
        tempDir: '/tmp',
        workingDirectory: '/work',
        bestieDir: '/data',
        configFile: '',
        conversationsDir: '/data/conversations',
        curlLibraryPath: '/app/lib/curl',
        caCertPath: '/app/lib/cert',
        creditsPath: '/app/CREDITS.md',
        serverExecutable: const ProgramCommand(executable: '/app/bin/server'),
      ),
    );
  });

  Future<AppContext> boot([String os = 'linux']) => AppContext.initialize(
    hostPlatform: FakePlatform(
      operatingSystem: os,
      script: Uri.file('/app/bin/bestie'),
      resolvedExecutable: '/app/bin/bestie',
      environment: {'HOME': '/home/test'},
    ),
    fileSystem: files,
    abi: Abi.linuxX64,
    bundled: true,
    platformRepository: platform,
  );

  Future<AppContext> withServer(
    _Server server, {
    ProviderRepository? providers,
  }) async {
    final runtime = await boot();
    final library = _Library();
    final downloads = _Downloads();
    final effects = _Effects();
    final speech = _Speech();
    when(effects.prepare).thenAnswer((_) async {});
    when(effects.dispose).thenAnswer((_) async {});
    when(speech.dispose).thenAnswer((_) async {});
    addTearDown(runtime.effects.dispose);
    addTearDown(runtime.speech.dispose);
    when(() => downloads.speechPacks).thenAnswer(
      (_) => runtime.downloads.speechPacks,
    );
    when(downloads.restore).thenAnswer((_) async => const LedgerRestored());
    when(downloads.dispose).thenAnswer((_) => runtime.downloads.dispose());
    when(() => server.gpuBusy).thenReturn(false);
    when(library.start).thenAnswer((_) async => const LedgerRestored());
    when(
      () => library.current,
    ).thenReturn(runtime.localModelsRepository.current);
    when(
      () => library.library,
    ).thenAnswer((_) => runtime.localModelsRepository.library);
    when(
      library.dispose,
    ).thenAnswer((_) => runtime.localModelsRepository.dispose());
    when(server.start).thenAnswer((_) async {});
    when(server.dispose).thenAnswer((_) async {});
    when(() => server.resumes).thenAnswer((_) => const Stream.empty());
    when(() => server.statusStream).thenAnswer((_) => const Stream.empty());
    when(() => server.gpuBusyChanges).thenAnswer((_) => const Stream.empty());
    when(() => server.status).thenReturn(const ServerIdle());
    when(library.prepareIndex).thenAnswer(
      (_) async => const IndexPublished(
        ModelIndex(version: ModelIndex.currentVersion, models: []),
      ),
    );
    final app = AppContext(
      platform: runtime.platform,
      platformRepository: runtime.platformRepository,
      terminalHost: runtime.terminalHost,
      shellUserland: runtime.shellUserland,
      httpClient: runtime.httpClient,
      builtInServerRepository: server,
      localModelsRepository: library,
      audio: audio,
      effects: effects,
      speech: speech,
      downloads: downloads,
      providerRepository: providers ?? runtime.providerRepository,
      userlandRepository: runtime.userlandRepository,
      configUseCase: runtime.configUseCase,
      openAiEndpointUseCase: runtime.openAiEndpointUseCase,
      openRouterUseCase: runtime.openRouterUseCase,
      fireworksUseCase: runtime.fireworksUseCase,
      configKeys: runtime.configKeys,
      configLayout: runtime.configLayout,
      configRepository: runtime.configRepository,
      hostPlatform: runtime.hostPlatform,
      fileSystem: runtime.fileSystem,
      processHostLocation: runtime.processHostLocation,
      editorPath: runtime.editorPath,
      sandboxModel: runtime.sandboxModel,
      bundled: runtime.bundled,
      clock: runtime.clock,
      clients: runtime.clients,
    );
    addTearDown(runtime.builtInServerRepository.dispose);
    if (providers != null) addTearDown(runtime.providerRepository.dispose);
    return app;
  }

  test('ACP binds tools and session-only permissions to its runtime', () async {
    registerFallbackValue(
      const AgentConfig(
        systemPrompt: '',
        sampling: SamplingOptions(seed: 0),
        reasoningMode: 'auto',
        compactionReasoningMode: 'auto',
        compactionRatio: 0.85,
        tools: [],
      ),
    );
    final providers = _Providers();
    final runtime = _Runtime();
    final agent = _Agent();
    const model = ProviderModelRef(providerId: 'local', modelId: 'test');
    final ready = ProviderStatusReady(
      model: const ResolvedModel(
        ref: model,
        name: 'test',
        providerName: 'Local',
        contextWindow: 4096,
        supportsTools: true,
      ),
      runtime: runtime,
      maxAgents: 1,
      deviceBytes: null,
    );
    when(() => providers.status).thenReturn(ready);
    when(() => providers.statusStream).thenAnswer((_) => Stream.value(ready));
    when(
      () => providers.reloadsStarting,
    ).thenAnswer((_) => const Stream.empty());
    when(providers.dispose).thenAnswer((_) async {});
    when(() => runtime.supportsImages).thenReturn(true);
    when(() => runtime.pool).thenAnswer((_) => const Stream.empty());
    when(() => runtime.spend).thenAnswer((_) => const Stream.empty());
    when(() => agent.events).thenAnswer((_) => const Stream.empty());
    when(
      () => runtime.startPrimary(config: any(named: 'config')),
    ).thenAnswer((_) async => StartPrimaryStarted(agent));
    when(
      () => runtime.disposeAgent(agent),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    final app = await withServer(_Server(), providers: providers);
    addTearDown(app.dispose);
    app.configRepository.applyLive({
      app.configKeys.sandbox.sandboxAgentShell.global: const ConfigEdit.set(
        false,
      ),
    });
    final host = AcpHost(app, model.qualified);
    final plan = await host.prepare('/work', null);
    final denied = MockClient((_) async => http.Response('', 403));
    await expectLater(
      http.runWithClient(
        () => host.open(plan, [
          McpServer('notes', McpHttp('https://example.org/mcp', {})),
        ]),
        () => denied,
      ),
      throwsA(
        isA<acp.RequestError>().having(
          (e) => e.message,
          'server',
          contains('notes'),
        ),
      ),
    );
    final conversation = await host.open(plan, []);
    expect(conversation.id, isNotEmpty);
    expect(conversation.sandbox.grantScope, GrantScope.session);
    final config =
        verify(
              () => runtime.startPrimary(config: captureAny(named: 'config')),
            ).captured.single
            as AgentConfig;
    expect(config.tools.map((t) => t.name), contains('view_image'));
    expect(config.systemPrompt, contains(model.qualified));
    registerFallbackValue(
      Transcript(id: TranscriptId.v7(), revision: 0, entries: const []),
    );
    when(agent.cancel).thenAnswer((_) async => const CancelAccepted());
    late SubmissionContext context;
    when(
      () => agent.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
      ),
    ).thenAnswer((invocation) async {
      context = invocation.namedArguments[#context] as SubmissionContext;
      return const RunAccepted();
    });
    expect(
      await conversation.agents.submit(
        message: 'hello',
        to: primaryAgentSessionId,
      ),
      isTrue,
    );
    final pending = context.pending(const []);
    expect(
      (pending.single.blocks.single as TranscriptParagraphBlock).text,
      contains('sandbox is disabled'),
    );
    context.accept(pending);
    expect(context.pending([pending.single.id]), isEmpty);
    when(() => runtime.disposeAgent(agent)).thenAnswer(
      (_) async => const DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.schedulerFailure,
      ),
    );
    await expectLater(host.close(), throwsA(isA<acp.RequestError>()));
    verify(() => runtime.disposeAgent(agent)).called(greaterThanOrEqualTo(1));
    when(
      () => runtime.disposeAgent(agent),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    await host.close();
    expect(context.pending(const []), isEmpty);
    verify(() => runtime.disposeAgent(agent)).called(1);
    when(
      () => runtime.startPrimary(config: any(named: 'config')),
    ).thenAnswer(
      (_) async =>
          const StartPrimaryRejected(reason: AgentRuntimeRejectionReason.busy),
    );
    await expectLater(
      host.open(plan, []),
      throwsA(
        isA<acp.RequestError>().having(
          (e) => e.message,
          'failure',
          contains('primary agent'),
        ),
      ),
    );
    await host.close();
  });

  test(
    'ACP disconnect stops provider startup without waiting for a model',
    () async {
      final providers = _Providers();
      const model = ProviderModelRef(providerId: 'local', modelId: 'loading');
      final statuses = StreamController<ProviderStatus>();
      addTearDown(statuses.close);
      when(
        () => providers.status,
      ).thenReturn(const ProviderStatusConnecting(model: model));
      when(() => providers.statusStream).thenAnswer((_) => statuses.stream);
      when(providers.dispose).thenAnswer((_) async {});
      final app = await withServer(_Server(), providers: providers);
      addTearDown(app.dispose);
      final host = AcpHost(app, model.qualified);
      final opening = host.open(await host.prepare('/work', null), []);
      await pumpEventQueue();
      expect(statuses.hasListener, isTrue);
      host.disconnect();
      await expectLater(
        opening,
        throwsA(
          isA<acp.RequestError>().having(
            (e) => e.message,
            'reason',
            contains('disconnected'),
          ),
        ),
      );
      verify(providers.stop).called(1);
      await host.close();
    },
  );

  test('a failed load reports the provider error before startup', () async {
    final providers = _Providers();
    const model = ProviderModelRef(providerId: 'local', modelId: 'busy');
    const failed = ProviderStatusFailed(
      model: model,
      failure: ProviderUnreachable('server busy'),
    );
    when(() => providers.statusStream).thenAnswer((_) => Stream.value(failed));
    when(providers.dispose).thenAnswer((_) async {});
    final app = await withServer(_Server(), providers: providers);
    addTearDown(app.dispose);
    final host = AcpHost(app, model.qualified);
    final plan = await host.prepare('/work', null);
    await expectLater(
      host.open(plan, []),
      throwsA(
        isA<acp.RequestError>().having(
          (e) => e.message,
          'failure',
          contains('server busy'),
        ),
      ),
    );
  });

  test('the TUI releases its session before restoring the terminal', () async {
    final terminal = _Terminal();
    final server = _Server();
    when(() => terminal.commands).thenReturn([]);
    when(terminal.dispose).thenAnswer((_) async {});
    when(terminal.restore).thenAnswer((_) async {});
    final app = await withServer(server);
    final tui = await TuiContext.open(app, terminal);
    expect(tui!.session.workingDirectory, '/work');
    expect(
      tui.session.agentsUseCase.availableTools.value.definitionFor('bash'),
      isNotNull,
    );
    await tui.dispose();
    verifyInOrder([server.dispose, terminal.dispose, terminal.restore]);
  });

  test(
    'cancelled startup releases audio before restoring the terminal',
    () async {
      final pending = Completer<void>();
      audioStartup = pending.future;
      final terminal = _Terminal();
      when(terminal.dispose).thenThrow(StateError('exit stream'));
      when(terminal.restore).thenAnswer((_) async {});
      final app = await withServer(_Server());
      final tui = await TuiContext.open(
        app,
        terminal,
        cancelled: Future<void>.value(),
      );
      expect(tui, isNull);
      expect(audioStarts, 1);
      final closing = TuiContext.releaseApplication(app, terminal);
      await pumpEventQueue();
      verifyNever(terminal.restore);
      pending.complete();
      await closing;
      await audio.prepare();
      expect(audioStarts, 1);
      verifyInOrder([
        app.effects.prepare,
        app.speech.dispose,
        app.effects.dispose,
        terminal.dispose,
        terminal.restore,
      ]);
    },
  );

  test('partial terminal setup preserves the original startup error', () async {
    final terminal = _Terminal();
    final failure = StateError('app initialization');
    when(terminal.dispose).thenThrow(StateError('terminal'));
    when(terminal.restore).thenAnswer((_) async {});
    await expectLater(() async {
      try {
        throw failure;
      } finally {
        await TuiContext.releaseApplication(null, terminal);
      }
    }, throwsA(same(failure)));
    verifyInOrder([terminal.dispose, terminal.restore]);
  });

  test('failed disposers cannot strand audio or the terminal', () async {
    final terminal = _Terminal();
    when(() => terminal.commands).thenReturn([]);
    when(terminal.dispose).thenThrow(StateError('terminal'));
    when(terminal.restore).thenAnswer((_) async {});
    final server = _Server();
    final app = await withServer(server);
    final tui = (await TuiContext.open(app, terminal))!;
    final speechStarted = Completer<void>();
    final speechEnd = Completer<void>();
    when(server.dispose).thenThrow(StateError('server'));
    when(app.speech.dispose).thenAnswer((_) {
      speechStarted.complete();
      return speechEnd.future;
    });
    when(app.effects.dispose).thenAnswer((_) async {
      await audio.prepare();
      throw StateError('effects');
    });

    final closing = tui.dispose();
    expect(tui.dispose(), same(closing));
    await speechStarted.future;
    verifyNever(app.effects.dispose);
    verifyNever(terminal.restore);
    speechEnd.completeError(StateError('speech'));
    await closing;
    await app.dispose();
    expect(audioStarts, 2, reason: 'effects still own the audio worker');
    await audio.prepare();
    expect(audioStarts, 2, reason: 'the audio worker cannot restart');
    verifyInOrder([
      server.dispose,
      app.localModelsRepository.dispose,
      app.speech.dispose,
      app.effects.dispose,
      app.downloads.dispose,
      terminal.dispose,
      terminal.restore,
    ]);
    verifyNoMoreInteractions(app.speech);
  });

  test(
    'ACP loads history from the session store and rejects damaged history',
    () async {
      final app = await boot();
      addTearDown(app.dispose);
      final host = AcpHost(app, null);
      final data = AgentSessionData(
        conversationId: '123',
        agentId: 'primary',
        workingDirectory: '/work',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        entries: const [],
      );
      await app.conversationStore.save(data);
      expect((await host.prepare('/work', '123')).history, data);
      files
          .file('/data/conversations/123/primary/session.json')
          .writeAsStringSync('{');
      await expectLater(
        host.prepare('/work', '123'),
        throwsA(isA<acp.RequestError>()),
      );
    },
  );

  test('resolves bundled assets without starting a model', () async {
    for (final os in ['linux', 'macos']) {
      final app = await boot(os);
      expect(app.editorPath, '/app/lib/bestie_edit');
      expect(app.processHostLocation, isA<PosixProcessHostLocation>());
      if (os == 'macos') await (await app.createSandbox()).dispose();
      await app.dispose();
    }
    await expectLater(boot('other'), throwsUnsupportedError);
  });
  test(
    'sessions release their tools independently on a shared runtime',
    () async {
      final app = await boot();
      addTearDown(app.dispose);
      for (var i = 0; i < 2; i++) {
        final session =
            await AppSession.open(
                  app,
                  mode: AppSessionMode.acp,
                  workingDirectory: '/work',
                  launch: McpLaunch(const [], const {}),
                )
                as AppSession;
        expect(
          session.agentsUseCase.availableTools.value.definitionFor('bash'),
          isNotNull,
        );
        expect(
          session.agentsUseCase.availableTools.value.definitionFor(
            'view_image',
          ),
          isNull,
        );
        expect(session.mcpStatus, isEmpty);
        await session.dispose();
        await session.dispose();
      }
    },
  );
  test('failed and cancelled startup release their partial sessions', () async {
    final app = await boot();
    addTearDown(app.dispose);
    final empty = McpLaunch(const [], const {});
    expect(
      await AppSession.open(
        app,
        mode: AppSessionMode.acp,
        workingDirectory: '/work',
        launch: empty,
        cancelled: Future<void>.value(),
      ),
      isA<AppSessionCancelled>(),
    );
    expect(
      await AppSession.open(
        app,
        mode: AppSessionMode.acp,
        workingDirectory: '/work',
        launch: McpLaunch(const [], const {'notes': McpRejected('missing')}),
      ),
      isA<AppSessionFailed>().having(
        (r) => r.reason,
        'reason',
        contains('notes'),
      ),
    );
  });
  test(
    'ACP rejects invalid paths, malformed models and disconnected launches',
    () async {
      final app = await boot();
      addTearDown(app.dispose);
      final host = AcpHost(app, 'missing-provider');
      final error = throwsA(isA<acp.RequestError>());
      await expectLater(host.prepare('/missing', null), error);
      await expectLater(host.prepare('/work', '../bad'), error);
      await expectLater(host.prepare('/work', '1234'), error);
      final plan = await host.prepare('/work', null);
      expect(plan.directory, '/work');
      await expectLater(
        host.open(plan, []),
        throwsA(
          isA<acp.RequestError>().having(
            (e) => e.message,
            'invalid override',
            contains('provider:model'),
          ),
        ),
      );
      host
        ..disconnect()
        ..disconnect();
      await expectLater(host.open(plan, []), error);
      await host.close();
    },
  );
  test('bundled credits fall back when the file is unavailable', () {
    expect(readCredits(files, platform.platform), contains('unavailable'));
    files.file('/app/CREDITS.md').writeAsStringSync('Authors');
    expect(readCredits(files, platform.platform), 'Authors');
  });
  test('each subagent gets the session workspace', () {
    const builder = FixedSubagentSystemPromptBuilder(
      dynamicPortion: 'Workspace /work',
    );
    expect(builder.build(), endsWith('Workspace /work'));
  });
}
