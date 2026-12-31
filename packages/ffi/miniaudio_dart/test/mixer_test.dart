import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Bindings extends Mock implements MiniaudioBindings {}

void main() {
  final device = Pointer<Void>.fromAddress(1);
  final samples = Pointer<Void>.fromAddress(2);
  late _Bindings api;

  setUpAll(() {
    registerFallbackValue(nullptr.cast<Uint8>());
    registerFallbackValue(nullptr.cast<bestie_ma_track_info>());
  });
  setUp(() {
    api = _Bindings();
    when(() => api.bestie_ma_create(true)).thenReturn(device);
  });

  test('incomplete adapters cannot start a route they cannot release', () {
    expect(NativeMixer.supportedBy((_) => true), isTrue);
    for (final missing in ['idle', 'close', 'share', 'attach', 'retire']) {
      expect(
        NativeMixer.supportedBy((name) => name != 'bestie_ma_$missing'),
        isFalse,
      );
    }
  });

  test(
    'warmup does not open hardware and only the owner can issue a token',
    () {
      using((arena) {
        final mixer = NativeMixer(api, arena);
        verifyNever(() => api.bestie_ma_start(device));
        verifyNever(() => api.bestie_ma_output_only(device));
        when(() => api.bestie_ma_output_only(device)).thenReturn(0);
        when(() => api.bestie_ma_share(device, false)).thenReturn(17);
        when(() => api.bestie_ma_suppressed(device)).thenReturn(true);
        expect(mixer.outputOnly(), 0);
        mixer.idle();
        verify(() => api.bestie_ma_idle(device)).called(1);
        expect(mixer.share(handsFree: false), 17);
        expect(mixer.suppressed, isTrue);
      });
      verify(() => api.bestie_ma_close(device)).called(1);
    },
  );

  test('empty and malformed files never produce a dangling clip', () {
    using((arena) {
      expect(NativeClip.load(api, arena, Uint8List(0)), isNull);
      when(() => api.bestie_ma_clip(any(), 3)).thenReturn(nullptr);
      expect(NativeClip.load(api, arena, Uint8List(3)), isNull);
    });
    verifyNever(() => api.bestie_ma_free_clip(any()));
  });

  test('the clip stays loaded across independent track controls', () {
    using((arena) {
      final mixer = NativeMixer(api, arena);
      final data = Uint8List.fromList([1, 2, 3]);
      when(() => api.bestie_ma_clip(any(), 3)).thenAnswer((call) {
        final bytes = call.positionalArguments.first as Pointer<Uint8>;
        expect(bytes.asTypedList(3), data);
        return samples;
      });
      final clip = NativeClip.load(api, arena, data)!;
      when(() => api.bestie_ma_play(device, samples, 1, false)).thenReturn(5);
      when(() => api.bestie_ma_play(device, samples, 0.5, true)).thenReturn(6);
      expect(mixer.play(clip, volume: 1, loop: false), 5);
      expect(mixer.play(clip, volume: 0.5, loop: true), 6);
      when(() => api.bestie_ma_track(device, 5, any())).thenReturn(false);
      when(() => api.bestie_ma_track(device, 6, any())).thenAnswer((call) {
        final info =
            call.positionalArguments.last as Pointer<bestie_ma_track_info>;
        info.ref.position = 192;
        return true;
      });
      expect(mixer.track(5), isNull);
      expect(mixer.track(6)!.position, 192);
      when(() => api.bestie_ma_pause(device, 6)).thenReturn(true);
      when(() => api.bestie_ma_resume(device, 6)).thenReturn(true);
      when(() => api.bestie_ma_seek(device, 6, 100)).thenReturn(true);
      when(() => api.bestie_ma_gain(device, 6, 0.1, 240)).thenReturn(true);
      when(() => api.bestie_ma_stop(device, 6, 480)).thenReturn(true);
      expect(mixer.pause(6), isTrue);
      expect(mixer.seek(6, 100), isTrue);
      expect(mixer.resume(6), isTrue);
      expect(mixer.gain(6, 0.1, 240), isTrue);
      expect(mixer.stop(6, 480), isTrue);
      mixer.retire(6);
      verify(() => api.bestie_ma_retire(device, 6)).called(1);
      verifyNever(() => api.bestie_ma_free_clip(any()));
    });
    verify(() => api.bestie_ma_free_clip(samples)).called(1);
  });
}
