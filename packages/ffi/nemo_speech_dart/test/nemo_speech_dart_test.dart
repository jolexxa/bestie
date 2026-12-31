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

  SpeechRecognizer create() => SpeechRecognizer(api, arena, asr: 'asr');

  setUpAll(() => registerFallbackValue(nullptr.cast<Char>()));
  setUp(() {
    api = _Nemo();
    arena = Arena();
    when(
      () => api.nemo_adapter_open_recognizer(any(), any(), 2048),
    ).thenAnswer((call) {
      final path = call.positionalArguments.first as Pointer<Char>;
      expect(path.cast<Utf8>().toDartString(), 'asr');
      return handle;
    });
  });
  tearDown(() => arena.releaseAll());

  test('invalid model paths never cross the native boundary', () {
    for (final asr in ['', 'asr\x00extra']) {
      expect(() => SpeechRecognizer(api, arena, asr: asr), throwsArgumentError);
    }
    verifyNever(() => api.nemo_adapter_open_recognizer(any(), any(), any()));
  });

  test('initialization failure propagates without releasing a null handle', () {
    when(
      () => api.nemo_adapter_open_recognizer(any(), any(), 2048),
    ).thenAnswer((call) {
      final error = call.positionalArguments[1] as Pointer<Char>;
      error[0] = 65;
      error[1] = 0;
      return nullptr;
    });
    expect(
      create,
      throwsA(isA<StateError>().having((e) => e.message, 'reason', 'A')),
    );
    arena.releaseAll(reuse: true);
    verifyNever(() => api.nemo_adapter_close(nullptr));
  });

  test('the owning arena closes the recognizer exactly once', () {
    create();
    arena
      ..releaseAll(reuse: true)
      ..releaseAll(reuse: true);
    verify(() => api.nemo_adapter_close(handle)).called(1);
  });

  test('full queues reject a frame and empty frames request a flush', () {
    final recognizer = create();
    final samples = arena<Float>(480);
    when(() => api.nemo_adapter_feed(handle, samples, 480)).thenReturn(false);
    when(() => api.nemo_adapter_feed(handle, nullptr, 0)).thenReturn(true);
    expect(recognizer.feed(samples, 480), isFalse);
    expect(recognizer.feed(nullptr, 0), isTrue);
  });

  test('recognition copies borrowed text and discards muted input', () {
    final recognizer = create();
    final samples = arena<Float>(480);
    final text = 'hi'.toNativeUtf8(allocator: arena).cast<Char>();
    when(() => api.nemo_adapter_feed(handle, samples, 480)).thenReturn(true);
    expect(recognizer.feed(samples, 480), isTrue);
    when(() => api.nemo_adapter_pending(handle)).thenReturn(1);
    expect(recognizer.pending, 1);
    when(() => api.nemo_adapter_message(handle)).thenReturn(text);
    final statuses = [0, 1, 2, -1];
    when(
      () => api.nemo_adapter_next(handle),
    ).thenAnswer((_) => statuses.removeAt(0));
    expect(recognizer.next(), isNull);
    final partial = recognizer.next()!;
    expect(partial.complete, isFalse);
    text[0] = 66;
    expect(partial.text, 'hi');
    expect(recognizer.next()!.complete, isTrue);
    expect(recognizer.next, throwsStateError);
    recognizer.reset();
    verify(() => api.nemo_adapter_reset(handle)).called(1);
  });
}
