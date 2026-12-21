// Native method overrides use the C symbol names.
// ignore_for_file: non_constant_identifier_names

import 'dart:ffi';

import 'package:engine_llama/engine_llama.dart';
import 'package:engine_llama/src/context/llama_context_engine.dart';
import 'package:engine_llama/src/native/llama_projector.dart';
import 'package:engine_protocol/engine_protocol.dart';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../../fixtures/fake_bindings.dart';
import '../../fixtures/image_bindings.dart';
import '../../fixtures/mocks.dart';

final class _Bindings extends FakeLlamaCppBindings {
  int size = 16;
  int written = 16;
  int restored = 16;
  int saves = 0;
  int reads = 0;

  @override
  int llama_state_get_size(Pointer<llama_context> ctx) => size;

  @override
  int llama_state_get_data(
    Pointer<llama_context> ctx,
    Pointer<Uint8> dst,
    int capacity,
  ) {
    saves++;
    expect(capacity, size);
    dst[0] = 42;
    return written;
  }

  @override
  int llama_state_set_data(
    Pointer<llama_context> ctx,
    Pointer<Uint8> src,
    int length,
  ) {
    reads++;
    expect(length, size);
    expect(src[0], 42);
    return restored;
  }
}

void main() {
  late _Bindings bindings;
  late MockLlamaClientApi client;
  late LlamaClient native;

  LlamaContext context({int size = 128, LlamaProjector? projector}) {
    final envelope = fakeEnvelope(contextSize: size);
    final value = LlamaContext(
      engine: LlamaContextEngine(
        client: client,
        projector: projector,
        model: fakeModelHandle,
        context: fakeContextHandle,
        envelope: envelope,
      ),
      envelope: envelope,
    );
    addTearDown(value.dispose);
    return value;
  }

  setUp(() {
    bindings = _Bindings();
    native = LlamaClient(bindings: bindings);
    client = stubbedLlamaClient(bindings: bindings);
    when(
      () => client.saveState(fakeContextHandle, maxBytes: 16),
    ).thenAnswer((_) => native.saveState(fakeContextHandle, maxBytes: 16));
  });

  test('only a restored projector inherits the cached image prefix', () {
    final api = ImageBindings();
    addTearDown(api.arena.releaseAll);
    String key(LlamaProjector encoder) {
      final input = encoder.prepare([image], addBos: false) as PromptPrepared;
      final result = input.prompt.embeddings.single.encoderId;
      input.resources?.dispose();
      return result;
    }

    final original = api.open();
    final fresh = api.open();
    final expected = key(original);
    expect(key(fresh), isNot(expected));
    final snapshot =
        context(projector: original).save(maxBytes: 16) as LlamaSnapshot;
    addTearDown(snapshot.dispose);
    expect(context().restore(snapshot), isFalse);
    expect(context(projector: fresh).restore(snapshot), isTrue);
    expect(key(fresh), expected);
  });

  test('rejects size errors, insufficient space and partial writes', () async {
    final source = context();
    for (final size in [0, 17]) {
      bindings.size = size;
      expect(source.save(maxBytes: 16), isA<LlamaSnapshotFailed>());
    }
    expect(bindings.saves, 0);
    bindings
      ..size = 16
      ..written = 15;
    expect(source.save(maxBytes: 16), isA<LlamaSnapshotFailed>());
    await source.dispose();
    expect(source.save(maxBytes: 16), isA<LlamaSnapshotFailed>());
    expect(bindings.saves, 1);
  });

  test(
    'keeps sampler ownership independent and restores sparse sequence IDs',
    () async {
      final source = context();
      const request = SequenceRequest(sampling: EngineSampling(seed: 37));
      for (var i = 0; i < 3; i++) {
        source.sequences.acquire(request);
      }
      source.sequences.release(1);
      final snapshot = source.save(maxBytes: 16) as LlamaSnapshot;
      addTearDown(snapshot.dispose);
      expect(snapshot.bytes, 16);
      expect(bindings.samplerCloneCalls, 2);
      expect(source.restore(snapshot), isFalse);
      await source.dispose();
      expect(source.restore(snapshot), isFalse);
      expect(context(size: 256).restore(snapshot), isFalse);
      expect(bindings.reads, 0);
      bindings.restored = 2;
      expect(context().restore(snapshot), isFalse);
      bindings.restored = 16;
      when(() => client.sequencePositionMax(any(), 2)).thenReturn(3);
      expect(context().restore(snapshot), isFalse);
      when(() => client.sequencePositionMax(any(), 2)).thenReturn(0);
      final target = context();
      expect(target.restore(snapshot), isTrue);
      expect(bindings.samplerCloneCalls, 4);
      snapshot.dispose();
      expect(context().restore(snapshot), isFalse);
      expect(
        (target.sequences.acquire(request) as RequestSequenceSucceeded)
            .sequence
            .id,
        1,
      );
      expect(target.sequences.release(2), isA<ReleaseSequenceSucceeded>());
    },
  );

  test('a failed capture leaves acquired sequences operational', () {
    final source = context();
    for (var i = 0; i < 2; i++) {
      source.sequences.acquire(
        const SequenceRequest(sampling: EngineSampling()),
      );
    }
    when(
      () => client.sequencePositionMin(any(), 1),
    ).thenThrow(StateError('read failed'));
    expect(source.save(maxBytes: 16), isA<LlamaSnapshotFailed>());
    expect(source.sequences.release(1), isA<ReleaseSequenceSucceeded>());
  });
}
