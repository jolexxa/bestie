import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ptts_dart/ptts_dart.dart';
import 'package:test/test.dart';

class _Bindings extends Mock implements PttsBindings {}

void main() {
  final handle = Pointer<Void>.fromAddress(1);
  late _Bindings api;
  late Arena arena;

  SpeechSynthesizer create({String model = 'model', String voice = 'Tilly'}) =>
      SpeechSynthesizer(api, arena, model: model, voice: voice);

  String decode(Object? pointer) =>
      (pointer! as Pointer<Char>).cast<Utf8>().toDartString();

  setUpAll(() => registerFallbackValue(nullptr.cast<Char>()));
  setUp(() {
    arena = Arena();
    api = _Bindings();
    when(() => api.ptts_adapter_open(any(), any(), any(), 2048)).thenAnswer((
      call,
    ) {
      expect(decode(call.positionalArguments[0]), 'model');
      expect(decode(call.positionalArguments[1]), 'Tilly');
      return handle;
    });
  });
  tearDown(() => arena.releaseAll());

  test('invalid paths never reach the adapter', () {
    for (final path in ['', 'name\x00other']) {
      expect(() => create(model: path), throwsArgumentError);
      expect(() => create(voice: path), throwsArgumentError);
    }
    verifyNever(() => api.ptts_adapter_open(any(), any(), any(), any()));
  });

  test('failed loads return a reason without closing a null handle', () {
    when(() => api.ptts_adapter_open(any(), any(), any(), 2048)).thenAnswer((
      call,
    ) {
      final error = call.positionalArguments[2] as Pointer<Char>;
      error[0] = 65;
      error[1] = 0;
      return nullptr;
    });
    expect(
      create,
      throwsA(isA<StateError>().having((e) => e.message, 'reason', 'A')),
    );
    arena.releaseAll(reuse: true);
    verifyNever(() => api.ptts_adapter_close(nullptr));
  });

  test('the owning arena releases the worker exactly once', () {
    final synth = create();
    when(() => api.ptts_adapter_rate(handle)).thenReturn(24000);
    expect(synth.rate, 24000);
    arena
      ..releaseAll(reuse: true)
      ..releaseAll(reuse: true);
    verify(() => api.ptts_adapter_close(handle)).called(1);
  });

  test('each sentence carries its own voice and UTF-8 text', () {
    final synth = create();
    for (final invalid in ['', 'start\x00end']) {
      expect(synth.speak(invalid, voice: 'test', speed: 1), isFalse);
      expect(synth.speak('hello', voice: invalid, speed: 1), isFalse);
    }
    verifyNever(
      () => api.ptts_adapter_speak_at_speed(handle, any(), any(), any()),
    );
    when(
      () => api.ptts_adapter_speak_at_speed(handle, any(), any(), any()),
    ).thenAnswer((call) {
      expect(decode(call.positionalArguments[1]), 'Café');
      expect(decode(call.positionalArguments[2]), 'Grub');
      expect(call.positionalArguments[3], 2);
      return true;
    });
    expect(synth.speak('Café', voice: 'Grub', speed: 2), isTrue);
    when(
      () => api.ptts_adapter_speak_at_speed(handle, any(), any(), any()),
    ).thenReturn(false);
    expect(synth.speak('full', voice: 'Tilly', speed: 1), isFalse);
    synth.cancel();
    verify(() => api.ptts_adapter_cancel(handle)).called(1);
  });

  test('polling distinguishes waiting, audio, end and errors', () {
    final synth = create();
    final samples = arena<Float>(SpeechSynthesizer.samplesPerChunk);
    final statuses = [0, 1024, -1, -2];
    when(
      () => api.ptts_adapter_read(handle, samples, 1024),
    ).thenAnswer((_) => statuses.removeAt(0));
    when(
      () => api.ptts_adapter_message(handle),
    ).thenReturn('failed'.toNativeUtf8(allocator: arena).cast());
    expect(synth.read(samples), 0);
    expect(synth.read(samples), 1024);
    expect(synth.read(samples), -1);
    expect(
      () => synth.read(samples),
      throwsA(isA<StateError>().having((e) => e.message, 'reason', 'failed')),
    );
  });
}
