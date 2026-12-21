import 'dart:typed_data';

import 'package:engine_llama/src/context/llama_context_engine.dart';
import 'package:engine_llama/src/context/llama_context_results.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:test/test.dart';

import '../../fixtures/image_bindings.dart';
import '../../fixtures/mocks.dart';

void main() {
  late ImageBindings api;
  late LlamaContextEngine engine;
  late IsolateCancellationTokenSource source;
  late PromptPrepared prepared;
  late PrefillRequest input;
  setUp(() {
    api = ImageBindings();
    source = IsolateCancellationTokenSource();
    final projector = api.open();
    engine = LlamaContextEngine(
      client: stubbedLlamaClient(bindings: api),
      model: fakeModelHandle,
      context: fakeContextHandle,
      envelope: fakeEnvelope(contextSize: 4096, maxBatchTokens: 512),
      projector: projector,
    );
    final id =
        (engine.acquire(const SequenceRequest(sampling: EngineSampling()))
                as AcquireLlamaSequenceSucceeded)
            .sequenceId;
    prepared = projector.prepare([image], addBos: false) as PromptPrepared;
    input = PrefillRequest(
      sequenceId: id,
      tokens: Int64List(0),
      embedding: prepared.prompt.embeddings.single,
      startPosition: 1,
      resources: prepared.resources,
    );
    addTearDown(api.arena.releaseAll);
    addTearDown(engine.dispose);
    addTearDown(prepared.resources!.dispose);
  });

  StepLlamaBatchResponse run() => engine.stepBatch(
    StepRequest(prefills: [input]),
    cancellationToken: source.token,
  );

  test('one encode consumes four batches and advances by positions', () {
    final result = run() as StepLlamaBatchSucceeded;
    expect(result.samples, isEmpty);
    final prefill = result.prefills.single;
    expect(prefill, isA<PrefillSequenceSucceeded>());
    expect(prefill.extent.tokenCount, 2040);
    expect(prefill.nextPosition, 61);
    expect(api.encodes, 1);
    expect(api.batches, 4);
    expect(api.batchLimit, 512);
  });

  test('refuses mixed batches and released input before encoding', () {
    expect(
      engine.stepBatch(StepRequest(prefills: [input, input])),
      isA<StepLlamaBatchFailed>(),
    );
    prepared.resources!.dispose();
    expect(run(), isA<StepLlamaBatchFailed>());
    expect(api.encodes, 0);
  });

  test('never uses chunks from another projector', () {
    final other = api.open();
    final data = other.prepare([image], addBos: false) as PromptPrepared;
    input = PrefillRequest(
      sequenceId: input.sequenceId,
      tokens: Int64List(0),
      embedding: input.embedding,
      startPosition: 1,
      resources: data.resources,
    );
    expect(run(), isA<StepLlamaBatchFailed>());
    expect(api.encodes, 0);
    data.resources!.dispose();
    other.dispose();
  });

  for (final failure in ['noncausal', 'encode', 'output', 'cursor']) {
    test('rejects $failure without committing an image step', () {
      api.fail = failure;
      expect(run(), isA<StepLlamaBatchFailed>());
      expect(api.batches, failure == 'cursor' ? 4 : 0);
    });
  }

  test('cancellation before encoding skips all native work', () {
    source.cancel();
    expect(run(), isA<StepLlamaBatchFailed>());
    expect(api.encodes, 0);
  });
  test('cancellation after encoding skips decode', () {
    api.afterEncode = source.cancel;
    expect(run(), isA<StepLlamaBatchFailed>());
    expect(api.batches, 0);
  });
  test(
    'a callback interrupts after the first batch without reporting progress',
    () {
      api.afterBatch = source.cancel;
      expect(run(), isA<StepLlamaBatchFailed>());
      expect(api.batches, 1);
    },
  );
}
