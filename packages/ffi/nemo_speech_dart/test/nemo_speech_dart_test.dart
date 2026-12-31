import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:test/test.dart';

class _Nemo extends Mock implements NemoSpeechBindings {}

void main() {
  final handle = Pointer<Void>.fromAddress(1);
  late _Nemo api;
  late Arena arena;

  SpeechModels create() => SpeechModels(
    api,
    arena,
    asr: 'asr',
    tts: 'tts',
    codec: 'codec',
    tokenizer: 'tokenizer',
  );

  setUpAll(() => registerFallbackValue(nullptr.cast<Char>()));
  setUp(() {
    api = _Nemo();
    arena = Arena();
    when(
      () => api.nemo_adapter_open(any(), any(), any(), any(), any(), 2048, -1),
    ).thenAnswer((call) {
      final paths = call.positionalArguments.take(4).cast<Pointer<Char>>();
      expect(paths.map((s) => s.cast<Utf8>().toDartString()), [
        'asr',
        'tts',
        'codec',
        'tokenizer',
      ]);
      return handle;
    });
  });
  tearDown(() => arena.releaseAll());

  test('diagnostic sessions can pin the synthesizer seed', () {
    when(
      () => api.nemo_adapter_open(any(), any(), any(), any(), any(), 2048, 42),
    ).thenReturn(handle);
    SpeechModels(
      api,
      arena,
      asr: 'asr',
      tts: 'tts',
      codec: 'codec',
      tokenizer: 'tokenizer',
      synthesisSeed: 42,
    );
    verify(
      () => api.nemo_adapter_open(any(), any(), any(), any(), any(), 2048, 42),
    ).called(1);
  });

  test('initialization failure propagates without releasing a null handle', () {
    when(
      () => api.nemo_adapter_open(any(), any(), any(), any(), any(), 2048, -1),
    ).thenAnswer((call) {
      final error = call.positionalArguments[4] as Pointer<Char>;
      error[0] = 65;
      return nullptr;
    });
    expect(
      create,
      throwsA(isA<StateError>().having((e) => e.message, 'reason', 'A')),
    );
    verifyNever(() => api.nemo_adapter_close(nullptr));
  });

  test('recognition copies borrowed text and discards muted input', () {
    final models = create();
    final samples = arena<Float>(480);
    final text = 'hi'.toNativeUtf8(allocator: arena).cast<Char>();
    when(() => api.nemo_adapter_feed(handle, samples, 480)).thenReturn(true);
    expect(models.feed(samples, 480), isTrue);
    when(() => api.nemo_adapter_pending(handle)).thenReturn(1);
    expect(models.pending, 1);
    when(() => api.nemo_adapter_message(handle)).thenReturn(text);
    final statuses = [0, 1, 2, -1];
    when(
      () => api.nemo_adapter_next(handle),
    ).thenAnswer((_) => statuses.removeAt(0));
    expect(models.next(), isNull);
    final partial = models.next()!;
    expect(partial.complete, isFalse);
    text[0] = 66;
    expect(partial.text, 'hi');
    expect(models.next()!.complete, isTrue);
    expect(models.next, throwsStateError);
    models.reset();
    verify(() => api.nemo_adapter_reset(handle)).called(1);
  });

  test('synthesis handles partial output, completion and failure', () {
    final models = create();
    final pcm = arena<Float>(1024);
    when(() => api.nemo_adapter_rate(handle)).thenReturn(22050);
    when(() => api.nemo_adapter_speak(handle, any())).thenAnswer((call) {
      final text = call.positionalArguments.last as Pointer<Char>;
      return text.cast<Utf8>().toDartString() == 'hello';
    });
    expect(models.rate, 22050);
    expect(models.speak('hello'), isTrue);
    final chunks = [0, 17, -1, -2];
    when(
      () => api.nemo_adapter_read(handle, pcm, 1024),
    ).thenAnswer((_) => chunks.removeAt(0));
    when(
      () => api.nemo_adapter_message(handle),
    ).thenReturn('failed'.toNativeUtf8(allocator: arena).cast());
    expect(models.read(pcm), 0);
    expect(models.read(pcm), 17);
    expect(models.read(pcm), -1);
    expect(() => models.read(pcm), throwsStateError);
    models.cancel();
    verify(() => api.nemo_adapter_cancel(handle)).called(1);
    arena.releaseAll(reuse: true);
    verify(() => api.nemo_adapter_close(handle)).called(1);
  });
}
