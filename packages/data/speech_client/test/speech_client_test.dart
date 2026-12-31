import 'package:mocktail/mocktail.dart';
import 'package:speech_client/speech_client.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:test/test.dart';

class _Runtime extends Mock implements SpeechRuntime {}

void main() {
  late _Runtime runtime;
  late SpeechClient client;
  const models = SpeechModels(
    asr: 'recognizer',
    tts: 'speaker',
    voice: 'tilly',
  );

  setUpAll(() {
    const libraries = SpeechLibraries(
      miniaudio: '',
      nemo: '',
      webrtc: '',
      ptts: '',
    );
    registerFallbackValue(libraries);
    registerFallbackValue(
      const SpeechConfiguration(
        libraries: libraries,
        models: models,
        sessionId: 0,
        generation: 0,
        muted: false,
      ),
    );
  });
  setUp(() {
    runtime = _Runtime();
    client = SpeechClient(
      runtime: runtime,
      libraries: const SpeechLibraries(
        miniaudio: 'audio',
        webrtc: 'echo',
        nemo: 'adapter',
        ptts: 'synthesizer',
      ),
    );
  });

  test(
    'pairs the verified model paths with the selected native libraries',
    () async {
      const opened = SpeechOpened(handsFree: false);
      when(() => runtime.open(any())).thenAnswer((_) async => opened);
      expect(
        await client.open(models, sessionId: 7, generation: 3, muted: true),
        same(opened),
      );
      final config =
          verify(() => runtime.open(captureAny())).captured.single
              as SpeechConfiguration;
      expect(config.sessionId, 7);
      expect(config.generation, 3);
      expect(config.muted, isTrue);
      expect(config.libraries.miniaudio, 'audio');
      expect(config.libraries.webrtc, 'echo');
      expect(config.libraries.nemo, 'adapter');
      expect(config.libraries.ptts, 'synthesizer');
      expect(config.models, same(models));
    },
  );

  test('checks the selected libraries with and without a pack', () async {
    const verified = SpeechVerified();
    const failure = SpeechVerificationFailed('unavailable');
    when(() => runtime.verify(any(), null)).thenAnswer((_) async => verified);
    when(() => runtime.verify(any(), models)).thenAnswer((_) async => failure);
    expect(await client.verify(null), same(verified));
    expect(await client.verify(models), same(failure));
    final libraries =
        verify(() => runtime.verify(captureAny(), null)).captured.single
            as SpeechLibraries;
    expect(libraries.miniaudio, 'audio');
    expect(libraries.webrtc, 'echo');
    expect(libraries.nemo, 'adapter');
    expect(libraries.ptts, 'synthesizer');
    verify(() => runtime.verify(libraries, models)).called(1);
    verifyNever(() => runtime.open(any()));
  });

  test('keeps the runtime event stream and control results intact', () async {
    const muted = MuteFailed('device lost');
    const spoken = SpeakFailed('busy');
    const stopped = InterruptFailed('stopped');
    const closed = SpeechCloseFailed('gone');
    final events = Stream<SpeechEvent>.value(const PlaybackFinished(5, 9));
    when(() => runtime.events).thenAnswer((_) => events);
    when(
      () => runtime.setMuted(muted: false, generation: 8),
    ).thenAnswer((_) async => muted);
    when(
      () => runtime.speak(13, 'hi', voice: 'grub'),
    ).thenAnswer((_) async => spoken);
    when(() => runtime.interrupt(13)).thenAnswer((_) async => stopped);
    when(runtime.close).thenAnswer((_) async => closed);
    expect(client.events, same(events));
    expect(await client.setMuted(muted: false, generation: 8), same(muted));
    expect(await client.speak(13, 'hi', voice: 'grub'), same(spoken));
    expect(await client.interrupt(13), same(stopped));
    expect(await client.close(), same(closed));
  });
}
