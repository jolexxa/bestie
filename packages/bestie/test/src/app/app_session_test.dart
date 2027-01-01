import 'dart:async';
import 'dart:ffi';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart' as history;
import 'package:agentic_session/testing.dart'
    show agentHandle, asstTE, emptyTranscript, ts;
import 'package:agentic_terminal/agentic_terminal.dart';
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
import 'package:conversation_store/conversation_store.dart' as saved;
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

class _Catalog extends Mock implements saved.ConversationCatalog {}

class _AcpClient extends Mock implements acp.AppContext {}

class _Opening extends Mock implements saved.ConversationOpened {}

class _Store extends Mock implements history.ConversationStore {}

class _TerminalHost extends Mock implements TerminalHost {}

class _Editor extends Mock implements AgentTerminal {}

class _Screen extends Mock implements Screen {}

history.SessionIdentity _identity(String id) => history.SessionIdentity(
  id: id,
  workingDirectory: '/work',
  createdAt: DateTime.utc(2026),
);

final _root = history.SessionRevision(
  id: 'root',
  version: 0,
  primaryId: primaryAgentSessionId,
  operations: const [],
);

_Opening _opening(
  history.SessionIdentity identity, {
  history.RewindDraft? draft,
}) {
  final opening = _Opening();
  final store = _Store();
  var head = history.SessionRestored(
    session: identity,
    revision: _root,
    updatedAt: identity.createdAt,
    entries: const {},
    draft: draft,
  );
  when(() => opening.restored).thenReturn(head);
  when(() => opening.store).thenReturn(store);
  when(opening.close).thenReturn(const saved.ConversationClosed());
  when(store.read).thenAnswer((_) async => head);
  when(() => store.commit(any())).thenAnswer((invocation) async {
    final change =
        invocation.positionalArguments.single as history.SessionChange;
    head = history.SessionRestored(
      session: change.session,
      revision: change.revision,
      updatedAt: change.updatedAt,
      entries: {...head.entries, ...change.entries},
      draft: change.draft,
    );
    return const history.Committed();
  });
  return opening;
}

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
  late _Catalog catalog;
  late List<_Opening> created;
  setUpAll(() {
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
    final identity = _identity('fallback');
    registerFallbackValue(identity);
    registerFallbackValue(
      history.SessionChange(
        session: identity,
        revision: _root,
        updatedAt: identity.createdAt,
      ),
    );
  });
  setUp(() {
    catalog = _Catalog();
    created = [];
    when(
      () => catalog.open(any()),
    ).thenAnswer((_) async => const saved.ConversationAbsent());
    when(
      () => catalog.create(
        any(),
        primaryId: any(named: 'primaryId'),
        revisionId: any(named: 'revisionId'),
      ),
    ).thenAnswer((invocation) async {
      final identity =
          invocation.positionalArguments.single as history.SessionIdentity;
      final opening = _opening(identity);
      created.add(opening);
      return opening;
    });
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
    conversationCatalog: catalog,
  );

  Future<AppContext> withServer(
    _Server server, {
    ProviderRepository? providers,
    TerminalHost? terminalHost,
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
      terminalHost: terminalHost ?? runtime.terminalHost,
      conversationCatalog: catalog,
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

  const acpModel = ProviderModelRef(providerId: 'local', modelId: 'test');

  Future<AppContext> acpApp(
    _Providers providers,
    _Runtime runtime,
    _Agent agent,
  ) async {
    final ready = ProviderStatusReady(
      model: const ResolvedModel(
        ref: acpModel,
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
    when(
      providers.dispose,
    ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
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
    return app;
  }

  test('ACP binds tools and session-only permissions to its runtime', () async {
    final providers = _Providers();
    final runtime = _Runtime();
    final agent = _Agent();
    final app = await acpApp(providers, runtime, agent);
    final host = AcpHost(app, acpModel.qualified);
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
    verify(created.single.close).called(1);
    final initial = await host.open(await host.prepare('/work', null), []);
    final locked = created.last;
    files.directory('/other').createSync();
    final next = await host.prepare('/other', initial.id);
    final invalidPlan = throwsA(isA<acp.RequestError>());
    await expectLater(host.open(next, []), invalidPlan);
    await expectLater(host.prepare('/work', null), invalidPlan);
    await host.close(next: next);
    await expectLater(host.open(plan, []), invalidPlan);
    verifyNever(locked.close);
    final conversation = await host.open(next, []);
    expect(conversation.id, initial.id);
    expect(conversation.agents, isNot(same(initial.agents)));
    expect(conversation.sandbox, isNot(same(initial.sandbox)));
    verifyNever(() => catalog.open(initial.id));
    final store = locked.store;
    verify(store.read).called(greaterThanOrEqualTo(2));
    expect(conversation.id, isNotEmpty);
    expect(conversation.sandbox.grantScope, GrantScope.session);
    final config =
        verify(
              () => runtime.startPrimary(config: captureAny(named: 'config')),
            ).captured.last
            as AgentConfig;
    expect(config.systemPrompt, contains('/other'));
    expect(config.tools.map((t) => t.name), contains('view_image'));
    expect(config.systemPrompt, contains(acpModel.qualified));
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
    await pumpEventQueue();
    final required = context.requirements(const []);
    expect(required.messages.single, contains('sandbox is disabled'));
    expect(required.current, isTrue);
    expect(context.pending(const []), isEmpty);
    expect(context.launch(const []), isTrue);
    expect(await context.accept(const []), isTrue);
    expect(context.requirements(const []).messages, required.messages);
    when(() => runtime.disposeAgent(agent)).thenAnswer(
      (_) async => const DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.schedulerFailure,
      ),
    );
    final replacement = await host.prepare('/work', null);
    final unused = created.last;
    await expectLater(host.close(next: replacement), invalidPlan);
    verify(unused.close).called(1);
    await expectLater(host.open(replacement, []), invalidPlan);
    await expectLater(host.prepare('/work', initial.id), invalidPlan);
    verifyNever(locked.close);
    verify(() => runtime.disposeAgent(agent)).called(greaterThanOrEqualTo(1));
    when(
      () => runtime.disposeAgent(agent),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    await host.close();
    verify(locked.close).called(1);
    expect(context.pending(const []), isEmpty);
    expect(context.launch(const []), isFalse);
    verify(() => runtime.disposeAgent(agent)).called(1);

    await host.open(await host.prepare('/work', null), []);
    final previous = created.last;
    final successor = await host.prepare('/other', null);
    final current = created.last;
    await host.close(next: successor);
    verify(previous.close).called(1);
    verifyNever(current.close);
    final active = await host.open(successor, []);
    final reuse = await host.prepare('/work', active.id);
    final activeStore = current.store;
    when(
      activeStore.read,
    ).thenAnswer((_) async => const history.SessionMissing());
    await expectLater(host.close(next: reuse), invalidPlan);
    verify(current.close).called(1);
    await expectLater(host.open(reuse, []), invalidPlan);

    final reopened = await host.open(await host.prepare('/work', null), []);
    final retiring = created.last;
    final abandoned = await host.prepare('/work', reopened.id);
    await host.close();
    verify(retiring.close).called(1);
    await expectLater(host.open(abandoned, []), invalidPlan);
    when(
      () => runtime.startPrimary(config: any(named: 'config')),
    ).thenAnswer(
      (_) async =>
          const StartPrimaryRejected(reason: AgentRuntimeRejectionReason.busy),
    );
    await expectLater(
      host.open(await host.prepare('/work', null), []),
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
    'ACP opening rejects an unsaved model card and keeps the lock',
    () async {
      final app = await acpApp(_Providers(), _Runtime(), _Agent());
      final host = AcpHost(app, acpModel.qualified);
      final plan = await host.prepare('/work', null);
      final held = created.single;
      final store = held.store;
      var full = true;
      when(
        () => store.commit(any(that: predicate((_) => full))),
      ).thenAnswer((_) async => const history.RolledBack('disk full'));
      await expectLater(host.open(plan, []), throwsA(isA<acp.RequestError>()));
      verifyNever(held.close);
      full = false;
      await host.close();
      verify(held.close).called(1);
    },
  );

  test(
    'ACP reload saves the original answer without rerunning inference',
    () async {
      final agent = _Agent();
      final app = await acpApp(_Providers(), _Runtime(), agent);
      final host = AcpHost(app, acpModel.qualified);
      final client = _AcpClient();
      when(
        () => client.notify('session/update', any<Object?>()),
      ).thenAnswer((_) async {});
      final events = StreamController<AgentRuntimeEvent>.broadcast();
      addTearDown(events.close);
      when(() => agent.events).thenAnswer((_) => events.stream);
      when(() => agent.handle).thenReturn(agentHandle);
      when(agent.cancel).thenAnswer((_) async => const CancelAccepted());
      registerFallbackValue(emptyTranscript());
      final launched = Completer<Transcript>();
      when(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
        ),
      ).thenAnswer((invocation) async {
        launched.complete(invocation.positionalArguments.single as Transcript);
        return const RunAccepted();
      });
      final conversation = await host.open(
        await host.prepare('/work', null),
        [],
      );
      await conversation.connect(client, replay: false);
      final result = expectLater(
        conversation.run('hello'),
        throwsA(
          isA<acp.RequestError>().having(
            (e) => e.message,
            'hint',
            contains('Reload'),
          ),
        ),
      );
      final input = await launched.future;
      final store = created.single.store;
      var full = true;
      when(
        () => store.commit(any(that: predicate((_) => full))),
      ).thenAnswer((_) async => const history.RolledBack('disk full'));
      final answer = asstTE('saved answer');
      events.add(
        AgentCompleted(
          agent: agentHandle,
          timestamp: DateTime.utc(2026),
          transcript: ts([...input.entries, answer]),
        ),
      );
      await result;
      full = false;
      final plan = await host.prepare('/work', conversation.id);
      await conversation.dispose();
      await host.close(next: plan);
      final restored = await host.open(plan, []);
      expect(restored.agents.history.last, answer);
      verify(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
        ),
      ).called(1);
      await host.close();
    },
  );

  test('application retries ACP release before closing the runtime', () async {
    final providers = _Providers();
    final runtime = _Runtime();
    final agent = _Agent();
    final app = await acpApp(providers, runtime, agent);
    final host = AcpHost(app, acpModel.qualified);
    await host.open(await host.prepare('/work', null), []);
    final held = created.single;
    when(() => runtime.disposeAgent(agent)).thenAnswer(
      (_) async => const DisposeAgentRejected(
        reason: AgentRuntimeRejectionReason.schedulerFailure,
      ),
    );
    host.disconnect();
    await expectLater(host.close(), throwsA(isA<acp.RequestError>()));
    expect(await app.dispose(), AppClose.pending);
    verifyNever(held.close);
    verifyNever(providers.dispose);
    when(
      () => runtime.disposeAgent(agent),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    expect(await app.dispose(), AppClose.closed);
    verifyInOrder([held.close, providers.dispose]);
    verifyNever(held.close);
  });

  test('a disconnected ACP preparation returns a late lock once', () async {
    final app = await boot();
    addTearDown(app.dispose);
    final pending = Completer<saved.ConversationOpened>();
    when(() => catalog.open('late')).thenAnswer((_) => pending.future);
    final host = AcpHost(app, null);
    final preparing = host.prepare('/work', 'late');
    final rejected = expectLater(preparing, throwsA(isA<acp.RequestError>()));
    await pumpEventQueue();
    host.disconnect();
    final closing = host.close();
    final late = _opening(_identity('late'));
    pending.complete(late);
    await rejected;
    await closing;
    await host.close();
    verify(late.close).called(1);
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
      when(
        providers.dispose,
      ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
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
    when(
      providers.dispose,
    ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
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

  test(
    'TUI swaps conversations while a live workspace editor survives',
    () async {
      final terminal = _Terminal();
      when(() => terminal.commands).thenReturn([]);
      when(terminal.dispose).thenAnswer((_) async {});
      when(terminal.restore).thenAnswer((_) async {});
      final editor = _Editor();
      final screen = _Screen();
      when(() => editor.screen).thenReturn(screen);
      when(() => editor.screenChanges).thenAnswer((_) => const Stream.empty());
      when(
        () => editor.exit,
      ).thenAnswer((_) => Completer<ProcessExit>().future);
      when(() => editor.pid).thenAnswer((_) async => 42);
      when(editor.close).thenAnswer((_) async {});
      final host = _TerminalHost();
      when(
        () => host.spawn(
          superviseTree: true,
          workingDirectory: '/work',
          executable: any(named: 'executable'),
          arguments: any(named: 'arguments'),
          environment: any(named: 'environment'),
          launchMode: ShellLaunchMode.interactive,
          rows: 24,
          cols: 80,
          scrollbackBytes: any(named: 'scrollbackBytes'),
          forwardHostResize: false,
        ),
      ).thenAnswer((_) async => TerminalSpawnSucceeded(editor));
      final app = await withServer(_Server(), terminalHost: host);
      final tui = (await TuiContext.open(app, terminal))!;
      addTearDown(tui.dispose);
      final tab = tui.workspace.openUserShell(rows: 24, cols: 80);
      await pumpEventQueue();
      expect(tab.screen, same(screen));
      final before = tui.sessions.value as TuiSession;
      final original = created.single;
      final id = before.session.agentRepository.conversationId;
      expect(await tui.load(before.openId, id), isA<ConversationLoaded>());
      verifyNever(() => catalog.open(id));
      expect(
        await tui.load(before.openId, 'missing'),
        isA<ConversationNotFound>(),
      );
      when(
        () => catalog.open('busy'),
      ).thenAnswer((_) async => const saved.ConversationBusy());
      expect(await tui.load(before.openId, 'busy'), isA<ConversationBusy>());
      when(
        () => catalog.open('damaged'),
      ).thenAnswer((_) async => const saved.ConversationUnavailable('corrupt'));
      expect(
        await tui.load(before.openId, 'damaged'),
        isA<ConversationUnreadable>(),
      );
      expect(tui.sessions.value, same(before));
      verifyNever(original.close);

      final loaded = _opening(_identity('saved'));
      when(() => catalog.open('saved')).thenAnswer((_) async => loaded);
      final load = tui.load(before.openId, 'saved');
      final stale = tui.clear(before.openId);
      expect(await load, isA<ConversationLoaded>());
      expect(await stale, isA<ConversationSuperseded>());
      final after = tui.sessions.value as TuiSession;
      expect(after.session.agentRepository.conversationId, 'saved');
      expect(after.openId, isNot(before.openId));
      expect(
        await tui.load(before.openId, 'late'),
        isA<ConversationSuperseded>(),
      );
      verifyNever(() => catalog.open('late'));
      expect(after.providerUseCase, isNot(same(before.providerUseCase)));
      expect(after.commandsUseCase, isNot(same(before.commandsUseCase)));
      verify(original.close).called(1);
      expect(tui.workspace.sessionFor(tab.id), same(tab));
      await pumpEventQueue();

      when(
        () => terminal.commands,
      ).thenThrow(StateError('commands unavailable'));
      expect(await tui.clear(after.openId), isA<ConversationUnreadable>());
      final failure = tui.sessions.value as TuiUnavailable;
      verify(loaded.close).called(1);
      final failed = created.last;
      verify(failed.close).called(1);
      expect(tui.workspace.sessionFor(tab.id), same(tab));
      when(() => terminal.commands).thenReturn([]);
      expect(await tui.retry(failure), isA<ConversationLoaded>());
      expect(await tui.retry(failure), isA<ConversationSuperseded>());
      final fresh = tui.sessions.value as TuiSession;
      expect(fresh.session.agentRepository.conversationId, isNot('saved'));
      expect(tui.workspace.sessionFor(tab.id), same(tab));
      expect(tab.screen, same(screen));
      verifyNever(editor.close);
      await tui.dispose();
      verify(editor.close).called(1);
    },
  );

  test(
    'a blocked TUI replacement returns the reservation and retries release',
    () async {
      final terminal = _Terminal();
      when(() => terminal.commands).thenReturn([]);
      when(terminal.dispose).thenAnswer((_) async {});
      when(terminal.restore).thenAnswer((_) async {});
      final app = await withServer(_Server());
      final tui = (await TuiContext.open(app, terminal))!;
      addTearDown(tui.dispose);
      final graph = tui.sessions.value as TuiSession;
      final original = created.single;
      await pumpEventQueue();
      final runtime = _Runtime();
      final agent = _Agent();
      final pending = Completer<StartPrimaryResult>();
      when(() => runtime.supportsImages).thenReturn(true);
      when(() => runtime.pool).thenAnswer((_) => const Stream.empty());
      when(() => runtime.spend).thenAnswer((_) => const Stream.empty());
      when(() => agent.events).thenAnswer((_) => const Stream.empty());
      when(
        () => runtime.startPrimary(config: any(named: 'config')),
      ).thenAnswer((_) => pending.future);
      when(() => runtime.disposeAgent(agent)).thenAnswer(
        (_) async => const DisposeAgentRejected(
          reason: AgentRuntimeRejectionReason.schedulerFailure,
        ),
      );
      final binding = graph.session.agentRepository.bindRuntime(runtime);
      final rejected = await tui.clear(graph.openId);
      pending.complete(StartPrimaryStarted(agent));
      await binding;
      expect(rejected, isA<ConversationBusy>());
      expect(tui.sessions.value, same(graph));
      final refused = created.last;
      verify(refused.close).called(1);
      verifyNever(original.close);

      expect(await tui.clear(graph.openId), isA<ConversationBusy>());
      final retry = tui.sessions.value as TuiUnavailable;
      final released = created.last;
      expect(released, isNot(same(refused)));
      verify(released.close).called(1);
      verifyNever(original.close);
      expect(await tui.retry(retry), isA<ConversationBusy>());
      expect(created.last, same(released));

      when(() => runtime.disposeAgent(agent)).thenAnswer(
        (_) async => const DisposeAgentDisposed(),
      );
      expect(await tui.retry(retry), isA<ConversationLoaded>());
      verify(original.close).called(1);
      expect(tui.sessions.value, isA<TuiSession>());
      expect(created.last, isNot(same(released)));
    },
  );

  test(
    'closing after a failed handoff leaves no graph to release twice',
    () async {
      final terminal = _Terminal();
      when(() => terminal.commands).thenReturn([]);
      when(terminal.dispose).thenAnswer((_) async {});
      when(terminal.restore).thenAnswer((_) async {});
      final app = await withServer(_Server());
      final tui = (await TuiContext.open(app, terminal))!;
      final graph = tui.sessions.value as TuiSession;
      when(() => terminal.commands).thenThrow(StateError('unavailable'));
      expect(await tui.clear(graph.openId), isA<ConversationUnreadable>());
      expect(tui.sessions.value, isA<TuiUnavailable>());
      expect(await tui.dispose(), isA<RuntimeDetached>());
      expect(created, hasLength(2));
      for (final opening in created) {
        verify(opening.close).called(1);
      }
      verify(terminal.restore).called(1);
    },
  );

  test('exit releases a pending reservation without binding it', () async {
    final terminal = _Terminal();
    when(() => terminal.commands).thenReturn([]);
    when(terminal.dispose).thenAnswer((_) async {});
    when(terminal.restore).thenAnswer((_) async {});
    final app = await withServer(_Server());
    final tui = (await TuiContext.open(app, terminal))!;
    final graph = tui.sessions.value as TuiSession;
    final pending = Completer<saved.ConversationOpened>();
    when(() => catalog.open('late')).thenAnswer((_) => pending.future);
    final load = tui.load(graph.openId, 'late');
    await pumpEventQueue();
    final close = tui.dispose();
    expect(tui.dispose(), same(close));
    final late = _opening(_identity('late'));
    pending.complete(late);
    expect(await load, isA<ConversationSuperseded>());
    expect(await close, isA<RuntimeDetached>());
    final initial = created.single;
    verifyInOrder([late.close, initial.close, terminal.restore]);
  });

  test('the TUI releases its session before restoring the terminal', () async {
    final terminal = _Terminal();
    final server = _Server();
    when(() => terminal.commands).thenReturn([]);
    when(terminal.dispose).thenAnswer((_) async {});
    when(terminal.restore).thenAnswer((_) async {});
    final app = await withServer(server);
    final tui = await TuiContext.open(app, terminal);
    final graph = tui!.sessions.value as TuiSession;
    expect(graph.session.workingDirectory, '/work');
    expect(
      graph.session.agentsUseCase.availableTools.value.definitionFor('bash'),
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

  test(
    'a provider lease still pending keeps application resources for retry',
    () async {
      final providers = _Providers();
      final server = _Server();
      final app = await withServer(server, providers: providers);
      when(
        providers.dispose,
      ).thenAnswer((_) async => const DisposeRuntimeFailed(message: 'busy'));
      final closing = app.dispose();
      expect(app.dispose(), same(closing));
      expect(await closing, AppClose.pending);
      verifyNever(server.dispose);
      verifyNever(app.localModelsRepository.dispose);
      when(
        providers.dispose,
      ).thenAnswer((_) async => const DisposeRuntimeSucceeded());
      expect(await app.dispose(), AppClose.closed);
      verifyInOrder([server.dispose, app.localModelsRepository.dispose]);
    },
  );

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
      final loaded = _opening(_identity('saved'));
      when(() => catalog.open('saved')).thenAnswer((_) async => loaded);
      expect((await host.prepare('/work', 'saved')).directory, '/work');
      await host.close();
      verify(loaded.close).called(1);

      final draft = _opening(
        _identity('draft'),
        draft: history.RewindDraft(
          id: 'draft',
          original: history.PositionChanged(
            id: 'position',
            agentId: primaryAgentSessionId,
            previousId: null,
          ),
        ),
      );
      when(() => catalog.open('draft')).thenAnswer((_) async => draft);
      when(
        () => catalog.open('busy'),
      ).thenAnswer((_) async => const saved.ConversationBusy());
      when(
        () => catalog.open('damaged'),
      ).thenAnswer((_) async => const saved.ConversationUnavailable('damaged'));
      for (final id in ['draft', 'busy', 'damaged']) {
        await expectLater(
          host.prepare('/work', id),
          throwsA(isA<acp.RequestError>()),
        );
      }
      verify(draft.close).called(1);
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
