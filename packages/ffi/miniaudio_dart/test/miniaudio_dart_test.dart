import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Audio extends Mock implements MiniaudioBindings {}

void main() {
  final device = Pointer<Void>.fromAddress(1);
  final converter = Pointer<Void>.fromAddress(2);
  late _Audio api;

  setUpAll(() => registerFallbackValue(nullptr.cast<bestie_ma_levels>()));
  setUp(() {
    api = _Audio();
    when(() => api.bestie_ma_create(true)).thenReturn(device);
  });

  test('authorization checks do not start the microphone', () {
    using((arena) {
      final session = DuplexDevice(api, arena, muted: true);
      when(api.bestie_ma_microphone_blocked).thenReturn(true);
      expect(session.microphoneBlocked, isTrue);
      when(api.bestie_ma_microphone_blocked).thenReturn(false);
      expect(session.microphoneBlocked, isFalse);
      verifyNever(() => api.bestie_ma_start(device));
    });
  });

  test('startup preserves the access denied result', () {
    using((arena) {
      final session = DuplexDevice(api, arena, muted: true);
      when(() => api.bestie_ma_start(device)).thenReturn(-6);
      expect(session.start(), DuplexDevice.accessDenied);
    });
  });

  test('queues remain offline until start and release their handle once', () {
    using((arena) {
      final session = DuplexDevice(api, arena, muted: true);
      verifyNever(() => api.bestie_ma_start(device));
      when(() => api.bestie_ma_start(device)).thenReturn(-7);
      expect(session.start(), -7);
      session
        ..setMuted(muted: false)
        ..discardCapture()
        ..flush();
      verify(() => api.bestie_ma_mute(device, false)).called(1);
      verify(() => api.bestie_ma_discard_capture(device)).called(1);
      verify(() => api.bestie_ma_flush(device)).called(1);
    });
    verify(() => api.bestie_ma_close(device)).called(1);
  });

  test('keeps capture and render in order and reports a short write', () {
    using((arena) {
      final input = arena<Float>(480);
      final output = arena<Float>(480);
      final session = DuplexDevice(api, arena, muted: true);
      when(() => api.bestie_ma_write(device, input, 480)).thenReturn(42);
      when(
        () => api.bestie_ma_process(device, input, output, 480),
      ).thenReturn(true);
      when(
        () => api.bestie_ma_read(device, input, output, 480),
      ).thenReturn(false);
      when(() => api.bestie_ma_status(device, any())).thenAnswer((call) {
        final status =
            call.positionalArguments.last as Pointer<bestie_ma_levels>;
        status.ref.queued = 42;
        return true;
      });
      expect(session.write(input, 480), 42);
      expect(session.transfer(input, output, 480), isTrue);
      expect(session.read(input, output, 480), isFalse);
      expect(session.refresh(), isTrue);
      expect(session.status.queued, 42);
    });
  });

  test('each utterance owns its own converter', () {
    using((arena) {
      final session = DuplexDevice(api, arena, muted: true);
      when(() => api.bestie_ma_resampler(0)).thenReturn(nullptr);
      expect(() => session.converter(0), throwsStateError);
      when(() => api.bestie_ma_resampler(22050)).thenReturn(converter);
      final input = arena<Float>(1024);
      final output = arena<Float>(8192);
      when(
        () => api.bestie_ma_convert(converter, input, 1024, output, 8192),
      ).thenReturn(2200);
      final resampler = session.converter(22050);
      expect(resampler.convert(input, 1024, output, 8192), 2200);
      resampler.dispose();
      verify(() => api.bestie_ma_free_resampler(converter)).called(1);
    });
  });
}
