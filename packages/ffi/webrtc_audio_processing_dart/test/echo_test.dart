import 'dart:ffi';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:webrtc_audio_processing_dart/src/bindings.g.dart';
import 'package:webrtc_audio_processing_dart/webrtc_audio_processing_dart.dart';

class _Api extends Mock implements EchoBindings {}

void main() {
  test('initialization failure unloads the library', () {
    final api = _Api();
    var released = false;
    when(api.bestie_apm_create).thenReturn(nullptr);
    expect(
      () => EchoProcessor.bind(api, () => released = true),
      throwsStateError,
    );
    expect(released, isTrue);
  });

  test('reads the latest speech probability only while attached', () {
    final api = _Api();
    final processor = Pointer<BestieApm>.fromAddress(1);
    when(api.bestie_apm_create).thenReturn(processor);
    when(() => api.bestie_apm_voice_probability(processor)).thenReturn(0.75);
    final echo = EchoProcessor.bind(api, () {});
    expect(echo.voiceProbability, 0.75);
    when(() => api.bestie_apm_voice_probability(processor)).thenReturn(0.25);
    expect(echo.voiceProbability, 0.25);
    echo.dispose();
    expect(echo.voiceProbability, 0);
    verify(() => api.bestie_apm_voice_probability(processor)).called(2);
  });

  test('forwards render, capture and delay, then releases in order once', () {
    final api = _Api();
    final processor = Pointer<BestieApm>.fromAddress(1);
    final render = Pointer<Float>.fromAddress(2);
    final capture = Pointer<Float>.fromAddress(3);
    when(api.bestie_apm_create).thenReturn(processor);
    when(() => api.bestie_apm_reset(processor)).thenReturn(0);
    when(
      () => api.bestie_apm_process(processor, render, capture, 40),
    ).thenReturn(0);
    when(
      () => api.bestie_apm_process(processor, render, capture, -1),
    ).thenReturn(-1);
    var releases = 0;
    final echo = EchoProcessor.bind(api, () {
      verify(() => api.bestie_apm_destroy(processor)).called(1);
      releases++;
    });
    expect(echo.process(render, capture, 40), isTrue);
    expect(echo.process(render, capture, -1), isFalse);
    expect(echo.reset(), isTrue);
    echo
      ..dispose()
      ..dispose();
    expect(releases, 1);
    expect(echo.reset(), isFalse);
    expect(echo.process(render, capture, 40), isFalse);
  });
}
