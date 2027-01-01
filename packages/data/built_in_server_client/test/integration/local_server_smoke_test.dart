// A smoke test reports what it saw.
// ignore_for_file: avoid_print
@Tags(['integration'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_runtime/agent_runtime.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:completion_protocol/completion_protocol.dart' as cp;
import 'package:file/local.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:process_host_posix/process_host_posix.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart' show ToolCallIdentity;

/// Starts the real server from source against a scratch bestie directory
/// whose index names one GGUF, then drives it the way bestie does.
/// Run with `dart test --run-skipped -t integration`; `BESTIE_SMOKE_GGUF`
/// overrides the model. To also exercise vision, set BESTIE_VISION_INDEX to
/// an index with both pairs and BESTIE_VISION_FIXTURES to a directory with
/// red.png, blue.png, blue.jpg and a larger red hd.png.
void main() {
  final home = Platform.environment['HOME'] ?? '';
  final gguf = File(
    Platform.environment['BESTIE_SMOKE_GGUF'] ??
        '$home/Dropbox/AI/models/Qwen3-1.7B-Q4_K_M.gguf',
  );
  const localId = 'qwen3-1.7b-q4_k_m-f157866c';
  final repoRoot = p.normalize(
    p.join(Directory.current.path, '..', '..', '..'),
  );

  BuiltInServerClient connectionFor(Directory bestieDir, int pid) =>
      BuiltInServerClient(
        fileSystem: const LocalFileSystem(),
        lockFile: serverLockFileFor(bestieDir.path, p.context),
        indexFile: p.join(
          modelsDirFor(bestieDir.path, p.context),
          ModelIndex.fileName,
        ),
        launch: BuiltInServerLaunch(
          command: ProgramCommand(
            executable: Platform.resolvedExecutable,
            arguments: [
              'run',
              p.join(repoRoot, 'packages/bestie_server/bin/bestie_server.dart'),
            ],
          ),
          bestieDir: bestieDir.path,
          logFile: serverLogFileFor(bestieDir.path, p.context),
        ),
        pid: pid,
        spawner: SupervisedServerSpawner(
          host: PosixProcessHost(
            spawnerBinaryPath: p.join(
              repoRoot,
              'packages/ffi/posix_spawner/assets/native',
              Platform.operatingSystem,
              Abi.current() == Abi.macosArm64 || Abi.current() == Abi.linuxArm64
                  ? 'arm64'
                  : 'x64',
              'spawner',
            ),
          ),
          environment: Platform.environment,
        ),
      );

  final indexPath = Platform.environment['BESTIE_VISION_INDEX'];
  final fixtures = Platform.environment['BESTIE_VISION_FIXTURES'];
  if (indexPath != null && fixtures != null) {
    test(
      'streams images through the local server',
      skip: 'Starts a real server and loads both vision models.',
      timeout: const Timeout(Duration(minutes: 8)),
      () async {
        final indexFile = File(indexPath);
        final index =
            (ModelIndex.decode(indexFile.readAsStringSync())
                    as ModelIndexDecoded)
                .index;
        final scratch = Directory.systemTemp.createTempSync('bestie_vision');
        addTearDown(() => scratch.deleteSync(recursive: true));
        File(p.join(modelsDirFor(scratch.path, p.context), ModelIndex.fileName))
          ..createSync(recursive: true)
          ..writeAsStringSync(index.toJson());
        final connection = connectionFor(scratch, pid)
          ..configure(
            const ModelLoadOptions(
              kvCacheType: KvCacheType.q8_0,
              contextCap: 8192,
            ),
          );
        addTearDown(connection.close);
        ProjectorPlacement? placement;
        final status = connection.modelStatusChanges
            .where((s) => s is ModelReady)
            .cast<ModelReady>()
            .listen(
              (ready) {
                placement = ready.placement;
                print('${ready.localId} projector on ${ready.placement?.name}');
              },
            );
        addTearDown(status.cancel);
        for (final profile in [
          ModelProfileId.qwen4exp,
          ModelProfileId.museGlimmer,
        ]) {
          final entry = index.models.firstWhere(
            (e) => e.profileId == profile && e.projector != null,
          );
          final load = await connection
              .load(
                ProviderModelLoadRequest(
                  modelId: entry.localId,
                  contextWindow: entry.trainedContextLength,
                  maxAgents: 3,
                ),
              )
              .result;
          if (load is ProviderModelLoadFailed) fail(load.failure.message);
          final model = (load as ProviderModelLoaded).model;
          try {
            await _vision(connection, model, entry, fixtures, placement);
          } finally {
            await model.release();
          }
        }
        final log = await File(
          serverLogFileFor(scratch.path, p.context),
        ).readAsString();
        for (final name in ['red.png', 'blue.png', 'blue.jpg', 'hd.png']) {
          final data = await File(p.join(fixtures, name)).readAsBytes();
          expect(log.contains(base64Encode(data).substring(0, 32)), isFalse);
        }
      },
    );
  }

  test(
    'spawns, attaches, loads, runs agents, and refuses a second owner',
    skip: 'Starts the real server and loads a model; run with --run-skipped.',
    timeout: const Timeout(Duration(minutes: 5)),
    () async {
      final bestieDir = Directory.systemTemp.createTempSync('bestie_smoke');
      addTearDown(() => bestieDir.deleteSync(recursive: true));
      _writeIndex(bestieDir.path, gguf, localId);
      print('bestie dir: ${bestieDir.path}');

      final first = connectionFor(bestieDir, pid);
      final listed = await first.models();
      final models = (listed as ProviderModelsListed).models;
      for (final entry in models) {
        print(
          'model ${entry.id}: ${entry.name}, ${entry.contextLength} ctx, '
          'reasoning ${entry.reasoning}',
        );
      }
      expect(models.single.id, localId);
      final request = ProviderModelLoadRequest(
        modelId: localId,
        contextWindow: models.single.contextLength!,
        maxAgents: 3,
      );

      final load = first.load(request);
      final steps = <String>[];
      load.progress.listen((progress) => steps.add('$progress'));
      final loaded = await load.result;
      print('load progress: ${steps.join(' ')}');
      final model = (loaded as ProviderModelLoaded).model;
      print(
        'loaded: ${model.contextWindow} ctx, ${model.maxAgents} agents, '
        '${model.deviceBytes} bytes',
      );

      final agents = model.runtime;
      expect(agents.supportsImages, isFalse);
      final snapshots = <ContextPoolSnapshot>[];
      agents.pool.listen(snapshots.add);

      final primary =
          (await agents.startPrimary(config: _config) as StartPrimaryStarted)
              .agent;
      final subagent =
          (await agents.startSubagent(config: _config, label: 'helper')
                  as StartSubagentStarted)
              .agent;
      print(
        'pool: ${snapshots.last.contextSize} ctx, '
        '${snapshots.last.reservedClaims} reserved, ${snapshots.last.leases}',
      );

      final turns = await Future.wait([
        _runTurn(primary, 'Name one primary color. One word.'),
        _runTurn(subagent, 'Name one planet. One word.'),
      ]);
      print('primary said: ${turns[0]}');
      print('subagent said: ${turns[1]}');
      expect(turns, everyElement(isNotEmpty));

      final second = connectionFor(bestieDir, pid + 1);
      final busy = await second.load(request).result;
      final refusal = (busy as ProviderModelLoadFailed).failure.message;
      print('second bestie: $refusal');
      expect(refusal, bestieServerBusyMessage(pid));

      await agents.dispose();
      await first.close();
      final third = connectionFor(bestieDir, pid + 2);
      var freed = await third.load(request).result;
      print('after the first closed: $freed');
      expect(freed, isA<ProviderModelLoaded>());

      final lockFile = File(serverLockFileFor(bestieDir.path, p.context));
      int serverPid() =>
          ServerLockFileMapper.fromJson(lockFile.readAsStringSync()).pid;
      final served = serverPid();
      for (var round = 0; round < 3; round++) {
        await (freed as ProviderModelLoaded).model.release();
        freed = await third.load(request).result;
        print('re-picked after a release: $freed (pid ${serverPid()})');
        expect(freed, isA<ProviderModelLoaded>());
        expect(serverPid(), served, reason: 'a release keeps the server');
      }

      await third.close();
      await second.close();
      final exited = Stopwatch()..start();
      while (Process.killPid(serverPid(), ProcessSignal.sigcont)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      print('the last server exited ${exited.elapsedMilliseconds} ms after');
      final lifecycle = RegExp('Listening|Waiting|Shutting|exit code');
      File(serverLogFileFor(bestieDir.path, p.context))
          .readAsLinesSync()
          .where(lifecycle.hasMatch)
          .forEach((line) => print('  server: $line'));
    },
  );

  test(
    'GPU recovery waits for the launching client after a server crash',
    skip: 'Starts and kills a disposable server.',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final dir = Directory.systemTemp.createTempSync('bestie_gpu');
      addTearDown(() => dir.deleteSync(recursive: true));
      final client = connectionFor(dir, pid);
      addTearDown(client.close);
      final attached = await client.attach() as BuiltInServerAttached;
      const reserve = ReserveGpu(id: 7, maxSnapshotBytes: 1);
      const bind = BindGpuCall(
        id: 7,
        identity: ToolCallIdentity(
          conversationId: 'chat',
          agentId: 'primary',
          responseId: 'response',
          callId: 'job',
        ),
      );
      expect(await client.controlGpu(reserve), isA<GpuReserved>());
      expect(await client.controlGpu(bind), isA<GpuCallRecorded>());
      final lost = client.untilDetached();
      Process.killPid(attached.pid, ProcessSignal.sigkill);
      await lost;
      final recovery = connectionFor(dir, pid);
      addTearDown(recovery.close);
      final blocked = await recovery.attach() as BuiltInServerAttached;
      expect(blocked.gpuBlock, isA<GpuStateUnreadable>());
      await client.controlGpu(const ReturnGpu(id: 7, confirmed: false));
      await recovery.release();
      final retry = await recovery.attach() as BuiltInServerAttached;
      final hold = retry.gpuBlock! as GpuHold;
      expect(hold.identity, bind.identity);
      expect(
        await recovery.controlGpu(RecoverGpu(id: 8, token: hold.token)),
        isA<GpuReturned>(),
      );
      await recovery.release();
    },
  );

  test(
    'tells how the server was lost',
    skip: 'Starts and kills the real server; run with --run-skipped.',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final bestieDir = Directory.systemTemp.createTempSync('bestie_lost');
      addTearDown(() => bestieDir.deleteSync(recursive: true));
      final logFile = serverLogFileFor(bestieDir.path, p.context);
      final client = connectionFor(bestieDir, pid);

      Future<DisconnectCause> killedWith(ProcessSignal signal) async {
        final attached = await client.attach() as BuiltInServerAttached;
        final detached = client.untilDetached();
        final watch = Stopwatch()..start();
        Process.killPid(attached.pid, signal);
        final cause = await detached;
        final failure = client.failureFor(
          BuiltInServerDisconnected(cause: cause),
        );
        print(
          '${signal.name} (pid ${attached.pid}) after '
          '${watch.elapsedMilliseconds} ms: $cause -> ${failure.message}',
        );
        return cause;
      }

      expect(await killedWith(ProcessSignal.sigsegv), isA<ServerExited>());
      expect(await killedWith(ProcessSignal.sigkill), isA<ServerExited>());
      final terminated = await killedWith(ProcessSignal.sigterm);
      print('sigterm cause: $terminated');

      final attached = await client.attach() as BuiltInServerAttached;
      final released = client.untilDetached();
      await client.release();
      print('release: ${await released}');
      while (Process.killPid(attached.pid, ProcessSignal.sigcont)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await client.close();
      final lifecycle = RegExp('Listening|Waiting|Shutting|exit code|gone');
      File(logFile)
          .readAsLinesSync()
          .where(lifecycle.hasMatch)
          .forEach((line) => print('  server: $line'));
    },
  );
}

const _config = AgentConfig(
  systemPrompt: 'Answer in one word.',
  sampling: SamplingOptions(seed: 7, temperature: 0.2),
  reasoningMode: 'off',
  compactionReasoningMode: 'off',
  compactionRatio: 0.8,
  tools: [],
);

Future<String> _runTurn(Agent agent, String prompt) async {
  final text = StringBuffer();
  final done = Completer<void>();
  final events = agent.events.listen((event) {
    switch (event) {
      case AgentTextDelta(:final text) when text.isNotEmpty:
        print('  ${agent.handle.id} ▸ $text');
      default:
        break;
    }
    if (event case AgentTextDelta(text: final delta)) text.write(delta);
    if (event is AgentCompleted || event is AgentFailed) {
      if (event case AgentFailed(:final reason, :final message)) {
        print('  ${agent.handle.id} failed: $reason $message');
      }
      if (!done.isCompleted) done.complete();
    }
  });
  final transcript = Transcript(
    id: TranscriptId.v7(),
    revision: 0,
    entries: [
      TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: Role.user,
        blocks: [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: prompt),
        ],
      ),
    ],
  );
  expect(await agent.run(transcript), isA<RunAccepted>());
  await done.future;
  await events.cancel();
  return text.toString().trim();
}

void _writeIndex(String bestieDir, File model, String localId) {
  final index = ModelIndex(
    version: ModelIndex.currentVersion,
    models: [
      ModelIndexEntry(
        localId: localId,
        files: [
          IndexedFile(
            path: model.path,
            size: model.lengthSync(),
            modifiedMicros: model.lastModifiedSync().microsecondsSinceEpoch,
          ),
        ],
        displayName: 'Qwen3 1.7B',
        profileId: ModelProfileId.qwen3,
        architecture: 'qwen3',
        fileType: 'Q4_K_M',
        sizeBytes: model.lengthSync(),
        trainedContextLength: 40960,
        reasoning: const ModelReasoningToggle(),
        defaultSampling: const ModelSamplingDefaults(),
        provenance: ModelScanned(root: model.parent.path),
        fingerprint: 'f157866c',
      ),
    ],
  );
  File(p.join(modelsDirFor(bestieDir, p.context), ModelIndex.fileName))
    ..createSync(recursive: true)
    ..writeAsStringSync(index.toJson());
}

Future<void> _vision(
  BuiltInServerClient connection,
  ProviderModel model,
  ModelIndexEntry entry,
  String fixtures,
  ProjectorPlacement? placement,
) async {
  final agents = model.runtime as CompletionAgentRuntime;
  expect(agents.supportsImages, isTrue);
  final primary =
      (await agents.startPrimary(config: _config) as StartPrimaryStarted).agent;
  final helper =
      (await agents.startSubagent(config: _config, label: 'helper')
              as StartSubagentStarted)
          .agent;
  const question = 'Which color is this image? Answer with one word.';
  cp.PromptImage image(String name) =>
      cp.PromptImage(File(p.join(fixtures, name)).readAsBytesSync());
  List<cp.CompletionMessage> direct(String name) => [
    cp.CompletionUserMessage.parts([
      image(name),
      const cp.PromptText(question),
    ]),
  ];
  Stream<cp.CompletionEvent> ask(
    Agent agent,
    List<cp.CompletionMessage> messages, {
    double? ratio,
    cp.CancellationToken cancellationToken = cp.CancellationToken.none,
  }) => agents.client.complete(
    cp.CompletionRequest(
      model: entry.localId,
      messages: messages,
      compactionRatio: ratio,
      reasoning: entry.profileId == ModelProfileId.museGlimmer
          ? const cp.CompletionReasoningEffort(cp.CompletionEffort.low)
          : const cp.CompletionReasoningDisabled(),
      agent: cp.AgentIdentity(
        id: agent.handle.id,
        kind: agent == primary
            ? cp.AgentIdentityKind.primary
            : cp.AgentIdentityKind.subagent,
      ),
      sampling: const cp.CompletionSampling(
        temperature: 0,
        maxOutputTokens: 128,
        seed: 7,
      ),
    ),
    cancellationToken: cancellationToken,
  );

  Future<int> answer(
    Agent agent,
    List<cp.CompletionMessage> messages,
    String color,
  ) async {
    final events = await ask(agent, messages).toList();
    if (events.last case cp.CompletionFailed(:final failure)) {
      fail(failure.message);
    }
    expect(events.last, isA<cp.CompletionFinished>());
    final text = events
        .whereType<cp.CompletionTextDelta>()
        .map((e) => e.text)
        .join()
        .trim();
    final tokens = events
        .whereType<cp.CompletionUsageReported>()
        .single
        .promptTokens;
    print('${entry.profileId.name} ${agent.handle.id} $text ($tokens tokens)');
    expect(text.toLowerCase().replaceAll('.', ''), color);
    return tokens;
  }

  final unreadable =
      (await ask(primary, [
                cp.CompletionUserMessage.parts([
                  cp.PromptImage(
                    Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
                  ),
                  const cp.PromptText(question),
                ]),
              ]).single
              as cp.CompletionFailed)
          .failure;
  expect(unreadable.kind, cp.CompletionFailureKind.badRequest);
  expect(unreadable.promptTokens, isNull);
  expect(
    unreadable.image,
    const cp.ImageRejection(0, cp.ImageRejectionKind.invalid),
  );

  final red = direct('red.png');
  final blue = direct('blue.png');
  final rows = await answer(primary, red, 'red');
  await answer(primary, blue, 'blue');
  final rejected =
      (await ask(primary, red, ratio: 0.0001).single as cp.CompletionFailed)
          .failure;
  expect(rejected.promptTokens, rows);
  expect(rejected.effectiveLimit, isPositive);
  await answer(primary, [
    const cp.CompletionUserMessage(question),
    const cp.CompletionAssistantMessage(
      text: '',
      toolCalls: [
        cp.CompletionToolCall(
          id: 'one',
          name: 'view_image',
          rawArguments: '{}',
        ),
      ],
    ),
    cp.CompletionToolResultMessage.parts(
      toolCallId: 'one',
      name: 'view_image',
      parts: [
        const cp.PromptText('Image: '),
        image('blue.jpg'),
        const cp.PromptText(' End of image.'),
      ],
    ),
  ], 'blue');
  await Future.wait([
    answer(primary, red, 'red'),
    answer(helper, blue, 'blue'),
  ]);
  final id = entry.profileId.index + 1;
  final reservation = await connection.controlGpu(
    ReserveGpu(id: id, maxSnapshotBytes: 2 * 1024 * 1024 * 1024),
  );
  expect(
    reservation,
    isA<GpuReserved>().having(
      (r) => r.snapshotBytes,
      'snapshot size',
      isPositive,
    ),
  );
  print(
    'Evicted ${entry.localId} with '
    '${(reservation as GpuReserved).snapshotBytes} bytes of state.',
  );
  final waiting = Future.wait([
    answer(primary, red, 'red'),
    answer(helper, blue, 'blue'),
  ]);
  expect(await connection.controlGpu(ReturnGpu(id: id)), GpuReturned(id: id));
  expect((await waiting).first, rows);

  if (placement == ProjectorPlacement.cpu) {
    final time = Stopwatch()..start();
    Duration? encoding;
    Duration? resumed;
    Duration? peerToken;
    Future<void>? peer;
    Future<void> text() async {
      await for (final event in ask(helper, [
        const cp.CompletionUserMessage('Reply with OK.'),
      ])) {
        if (event is cp.CompletionTextDelta ||
            event is cp.CompletionReasoningDelta) {
          peerToken ??= time.elapsed;
        }
        if (event is cp.CompletionFailed) fail(event.failure.message);
      }
    }

    await for (final event in ask(primary, direct('hd.png'))) {
      if (event is cp.CompletionFailed) fail(event.failure.message);
      if (event is! cp.CompletionPrefillProgressed) continue;
      if (event.imageStage == cp.ImageStage.encoding) {
        encoding ??= time.elapsed;
        peer ??= text();
      } else if (encoding != null) {
        resumed ??= time.elapsed;
      }
    }
    await peer;
    print(
      'CPU encoding $encoding, first peer token $peerToken, '
      'prefill resumed $resumed',
    );
    expect(encoding, isNotNull);
    expect(peerToken, isNotNull);
    expect(resumed, isNotNull);
    expect(peerToken, lessThan(resumed!));
  }
  final cancel = cp.CancellationTokenSource();
  final cpu = placement == ProjectorPlacement.cpu;
  final interrupted =
      await ask(
        primary,
        cpu ? red : direct('hd.png'),
        cancellationToken: cancel.token,
      ).map((event) {
        if (event is cp.CompletionPrefillProgressed &&
            (!cpu || event.imageStage == cp.ImageStage.encoding) &&
            !cancel.token.isCancellationRequested) {
          cancel.cancel();
        }
        return event;
      }).toList();
  expect(cancel.token.isCancellationRequested, isTrue);
  expect(
    (interrupted.last as cp.CompletionFailed).failure.kind,
    cp.CompletionFailureKind.cancelled,
  );
  await answer(primary, red, 'red');
}
