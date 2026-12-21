import 'dart:typed_data';

import 'package:engine_llama/src/native/llama_projector.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:test/test.dart';

import '../../fixtures/image_bindings.dart';

void main() {
  late ImageBindings api;
  late LlamaProjector projector;
  setUp(() {
    api = ImageBindings();
    projector = api.open();
    addTearDown(api.arena.releaseAll);
    addTearDown(projector.dispose);
  });
  test(
    'copies text and counts both wrappers once while holding image chunks',
    () {
      final parts = [const PromptText('hi'), image];
      final result = projector.prepare(parts, addBos: true) as PromptPrepared;
      expect(api.bos, isTrue);
      expect(api.externalFallback, isFalse);
      expect(api.bitmapsFreed, 1);
      expect(api.chunksFreed, 0);
      expect(result.prompt.tokens, [1, 3]);
      expect(result.prompt.length, 2042);
      expect(result.prompt.positionAt(2042), 62);
      expect(result.prompt.embeddings.single.fingerprint, 'digest:0');
      final other = api.open();
      final next = other.prepare(parts, addBos: false) as PromptPrepared;
      expect(next.prompt.commonPrefix(result.prompt), 1);
      result.resources!
        ..dispose()
        ..dispose();
      next.resources!.dispose();
      other.dispose();
      expect(api.chunksFreed, 2);
    },
  );
  test('the CPU worker propagates library startup errors', () async {
    const encoder = CpuBatchEncoder('/missing/mtmd');
    await expectLater(encoder(0), throwsArgumentError);
  });

  for (final failure in ['allocate', 'add', 'encode']) {
    test('releases a rejected CPU batch at $failure', () async {
      final cpu = api.open(encodeBatch: (_) async => 1);
      addTearDown(cpu.dispose);
      final input = cpu.prepare([image], addBos: false) as PromptPrepared;
      final resources = input.resources! as BackgroundEmbeddings;
      api.fail = failure;
      expect(
        await resources.encode(input.prompt.embeddings.single),
        isA<EncodingFailed>(),
      );
      resources.dispose();
      expect(api.batchesFreed, failure == 'allocate' ? 0 : 1);
    });
  }

  test('rejects invalid budgets before decoding a single pixel', () {
    for (final parts in [
      [PromptImage(Uint8List(0))],
      [PromptImage(Uint8List(4))],
      [PromptImage(Uint8List(16 * 1024 * 1024 + 1))],
      List.filled(9, image),
    ]) {
      expect(
        projector.prepare(parts, addBos: false),
        isA<PromptPreparationFailed>(),
      );
    }
    api
      ..width = 4096
      ..height = 4096;
    expect(
      projector.prepare([image, image], addBos: false),
      isA<PromptPreparationFailed>(),
    );
    api
      ..width = 8193
      ..height = 1;
    expect(
      projector.prepare([image], addBos: false),
      isA<PromptPreparationFailed>(),
    );
    expect(api.decoded, 0);
  });
  for (final failure in [
    'header',
    'bitmap',
    'allocate',
    'tokenize',
    'chunk',
    'text',
    'id',
    'audio',
    'count',
    'suffix',
  ]) {
    test('cleans up after $failure failure', () {
      api.fail = failure;
      expect(
        projector.prepare([image], addBos: false),
        isA<PromptPreparationFailed>(),
      );
      expect(api.bitmapsFreed, ['header', 'bitmap'].contains(failure) ? 0 : 1);
      expect(
        api.chunksFreed,
        ['header', 'bitmap', 'allocate'].contains(failure) ? 0 : 1,
      );
    });
  }
  test('rejects a closed encoder', () {
    projector.dispose();
    expect(
      projector.prepare([image], addBos: false),
      isA<PromptPreparationFailed>(),
    );
  });
}
