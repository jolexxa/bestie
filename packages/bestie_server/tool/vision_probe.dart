/// Opt-in native smoke test. Supply the runtime and common libraries, Bestie's
/// model index, a fixture directory and one or more local ID/projector pairs.
/// Create the fixtures with ImageMagick in that directory.
///
///     magick -size 96x96 xc:red PNG24:red.png
///     magick -size 96x96 xc:blue PNG24:blue.png
///     magick -size 96x96 xc:blue blue.jpg
///     magick -size 1920x1080 xc:red PNG24:hd.png
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bestie_server/bestie_server.dart';
import 'package:engine_completions/engine_completions.dart';
import 'package:engine_llama/engine_llama.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:engine_scheduler/engine_scheduler.dart';
import 'package:engine_templates/engine_templates.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:local_server/local_server.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:tool_protocol/tool_protocol.dart';

part 'vision_recovery.dart';

const _sampling = EngineSampling(temperature: 0, seed: 1);
const _question = 'Which color is this image? Answer with one word.';

void _check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main(List<String> args) async {
  if (args.length < 6 || args.length.isOdd) {
    throw ArgumentError(
      'Expected runtime common index fixtures localId projector '
      '[localId projector ...]',
    );
  }
  final catalog =
      ModelIndex.decode(await File(args[2]).readAsString())
          as ModelIndexDecoded;
  late _ObservedLoader loader;
  final start = await LlamaEngineStarter(
    threads: 6,
    libraries: LlamaBackendLibraries(
      runtimeLibraryPath: args[0],
      commonLibraryPath: args[1],
    ),
    spawnLoader: (backend) async {
      final result = await LlamaModelLoader.spawn(backend);
      if (result is! LlamaSpawnModelLoaderSucceeded) return result;
      loader = _ObservedLoader(result.loader);
      return LlamaSpawnModelLoaderSucceeded(loader);
    },
  ).start(LineServerLog(stdout.writeln));
  final engine = (start as ModelEngineStarted).engine;
  try {
    for (var i = 4; i < args.length; i += 2) {
      final entry = catalog.index.models.singleWhere(
        (item) => item.localId == args[i],
      );
      final last = await engine
          .load(
            ModelEngineRequest(
              entry: entry,
              projectorPath: args[i + 1],
              maxAgents: 3,
              kvCacheType: KvCacheType.q8_0,
            ),
          )
          .last;
      if (last is ModelEngineFailed) throw StateError(last.reason);
      final loaded = (last as ModelEngineLoaded).model;
      try {
        await _Probe(entry, loaded.runtime, loader.created, args[3]).run();
      } finally {
        await loaded.runtime.dispose();
        await loaded.unload();
      }
      _check(loader.disposed, 'Model was not released.');
      stdout.writeln('PASS ${entry.localId}');
    }
  } finally {
    await engine.close();
  }
}

final class _Probe {
  _Probe(this.entry, this.runtime, this.created, this.directory);
  final ModelIndexEntry entry;
  final EngineCompletionRuntime runtime;
  final LlamaCreateContextSucceeded created;
  final String directory;
  bool get muse => entry.profileId == ModelProfileId.museGlimmer;
  String get mode => muse ? 'low' : 'off';
  PromptImage image(String name) =>
      PromptImage(File(p.join(directory, name)).readAsBytesSync());

  List<PromptMessage> direct(PromptImage input) => [
    PromptUserMessage.parts([input, const PromptText(_question)]),
  ];

  Future<void> run() async {
    _check(
      await runtime.openPrimary('main') is AgentLeaseOpened,
      'Lease failed.',
    );
    final bad = await runtime.complete(
      EngineCompletionRequest(
        agentId: 'main',
        sampling: _sampling,
        reasoningMode: mode,
        messages: direct(
          PromptImage(Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10])),
        ),
      ),
    );
    _check(
      bad is EngineCompletionRejected &&
          bad.reason == EngineCompletionRejection.promptUnreadable &&
          runtime.pool.agents.single.usedTokens == 0,
      'Corrupt image reached prefill.',
    );
    await answer(direct(image('red.png')), 'red');
    final changed = await answer(direct(image('blue.png')), 'blue');
    _check(
      changed.cachedTokens < changed.promptTokens - (muse ? 16 : 9),
      'Reused changed pixels.',
    );
    await answer([
      const PromptUserMessage(_question),
      const PromptAssistantMessage(
        toolCalls: [
          ToolCallDefault(id: 'one', name: 'view_image', arguments: {}),
        ],
      ),
      PromptToolMessage.parts(
        name: 'view_image',
        toolCallId: 'one',
        parts: [image('blue.jpg')],
      ),
    ], 'blue');
    final hd = direct(image('hd.png'));
    final usage = await answer(hd, 'red');
    await simultaneousImages();
    final repeat = await answer(hd, 'red');
    final formatter =
        ModelProfiles.profileFor(entry.profileId).formatter
            as ImagePromptFormatter;
    final input =
        created.preparer!.prepare(
              formatter.formatParts(
                messages: hd,
                tools: const [],
                reasoningMode: mode,
              ),
              addBos: formatter.addBos,
            )
            as PromptPrepared;
    try {
      final span = input.prompt.embeddings.single;
      final extent = span.extent;
      _check(
        extent.tokenCount == (muse ? 1008 : 2040) &&
            extent.positionCount == (muse ? 1008 : 60),
        'Wrong 1080p extent.',
      );
      _check(
        usage.promptTokens == input.prompt.tokens.length + extent.tokenCount &&
            repeat.promptTokens == usage.promptTokens,
        'Wrong prompt usage.',
      );
      _check(repeat.cachedTokens >= span.end, 'Repeated image was re-encoded.');
      await runtime.closeAll();
      _exerciseRecovery(created.context, input);
    } finally {
      input.resources!.dispose();
    }
  }

  Future<void> simultaneousImages() async {
    final primaryRows = runtime.pool.agents.single.usedTokens;
    for (final agent in ['a', 'b']) {
      _check(
        await runtime.openSubagent(agent) is AgentLeaseOpened,
        'Cannot open $agent.',
      );
    }
    final results = await Future.wait([
      answer(direct(image('red.png')), 'red', agent: 'a'),
      answer(direct(image('blue.png')), 'blue', agent: 'b'),
    ]);
    final pool = runtime.pool;
    _check(
      pool.agents.length == 3 &&
          pool.agents.singleWhere((a) => a.id == 'main').usedTokens ==
              primaryRows,
      'Subagents disturbed the primary.',
    );
    for (var i = 0; i < results.length; i++) {
      final id = i == 0 ? 'a' : 'b';
      final lease = pool.agents.singleWhere((a) => a.id == id);
      final usage = results[i];
      _check(
        lease.usedTokens == usage.promptTokens + usage.completionTokens &&
            lease.pendingTokens == 0,
        'Wrong subagent occupancy for $id.',
      );
      await runtime.close(id);
    }
    stdout.writeln('Concurrent image turns passed.');
  }

  Future<EngineCompletionUsage> answer(
    List<PromptMessage> messages,
    String color, {
    String agent = 'main',
  }) async {
    final result = await runtime.complete(
      EngineCompletionRequest(
        agentId: agent,
        messages: messages,
        reasoningMode: mode,
        sampling: _sampling,
        maxTokens: 128,
      ),
    );
    if (result is EngineCompletionRejected) throw StateError(result.message);
    final events = await (result as EngineCompletionStarted).events.toList();
    if (events.last case EngineCompletionFailed(:final message)) {
      throw StateError(message);
    }
    final text = events
        .whereType<EngineCompletionTextDelta>()
        .map((e) => e.text)
        .join()
        .trim();
    final usage = (events.last as EngineCompletionFinished).usage;
    stdout.writeln(
      'Answer $text for $agent, ${usage.promptTokens} rows, '
      '${usage.cachedTokens} cached, '
      'prefill ${usage.promptTime}',
    );
    _check(text.toLowerCase().replaceAll('.', '') == color, 'Expected $color.');
    return usage;
  }
}

/// Observe the real context for a scheduler probe once all chat leases close.
final class _ObservedLoader implements LlamaModelLoader {
  _ObservedLoader(this.inner);
  final LlamaModelLoader inner;
  late LlamaCreateContextSucceeded created;
  bool disposed = false;

  @override
  Future<LlamaLoadModelResult> load(
    LlamaModelLoadRequest request, {
    void Function(double)? onProgress,
  }) async {
    disposed = false;
    final result = await inner.load(request, onProgress: onProgress);
    if (result is! LlamaLoadModelSucceeded) return result;
    return LlamaLoadModelSucceeded(_ObservedModel(result.model, this));
  }

  @override
  Future<LlamaDeviceInfoResult> getDeviceInfo() => inner.getDeviceInfo();
  @override
  Future<LlamaFitMaxContextResult> fitMaxContext(
    LlamaFitMaxContextRequest request,
  ) => inner.fitMaxContext(request);
  @override
  Future<LlamaModelLoaderCloseResult> close() => inner.close();
}

final class _ObservedModel implements LlamaModel {
  _ObservedModel(this.inner, this.loader);
  final LlamaModel inner;
  final _ObservedLoader loader;
  @override
  LlamaTokenization get tokenizer => inner.tokenizer;
  @override
  Future<LlamaCreateContextResult> createContext(
    LlamaCreateContextRequest request,
  ) async {
    final result = await inner.createContext(request);
    if (result is LlamaCreateContextSucceeded) loader.created = result;
    return result;
  }

  @override
  Future<DisposeModelResult> dispose() async {
    final result = await inner.dispose();
    loader.disposed = result is ModelDisposed;
    return result;
  }
}
