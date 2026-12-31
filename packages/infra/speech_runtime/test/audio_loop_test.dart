import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:ptts_dart/ptts_dart.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/src/audio_loop.dart';
import 'package:speech_runtime/src/requests.dart';
import 'package:test/test.dart';

import 'fixture.dart';

class _Watchdog extends Mock implements Stopwatch {}

class _Recognizer extends Mock implements SpeechRecognizer {}

class _Synthesizer extends Mock implements SpeechSynthesizer {}

class _Device extends Mock implements DuplexEndpoint {}

class _Events extends Mock implements IsolateEventSink {}

class _Resampler extends Mock implements Resampler {}

void main() {
  late Arena arena;
  late _Recognizer recognizer;
  late _Synthesizer synthesizer;
  late _Device device;
  late _Resampler converter;
  late _Events events;
  late bestie_ma_levels levels;
  late AudioLoop loop;
  late _Watchdog watchdog;
  var available = 0;
  var echoFrames = 0;
  var resets = 0;
  var probability = 0.0;
  var resetSucceeds = true;
  var amplitude = 0.0;
  var speaker = 0.0;

  setUpAll(() => registerFallbackValue(nullptr.cast<Float>()));
  setUp(() {
    arena = Arena();
    recognizer = _Recognizer();
    synthesizer = _Synthesizer();
    device = _Device();
    converter = _Resampler();
    events = _Events();
    watchdog = _Watchdog();
    when(() => watchdog.elapsed).thenReturn(Duration.zero);
    levels = arena<bestie_ma_levels>().ref..delay_ms = 30;
    available = 0;
    amplitude = 0.0;
    speaker = 0.0;
    echoFrames = 0;
    resets = 0;
    probability = 0;
    resetSucceeds = true;
    when(device.refresh).thenReturn(true);
    when(() => device.status).thenReturn(levels);
    when(() => device.converter(22050)).thenReturn(converter);
    when(() => synthesizer.rate).thenReturn(22050);
    when(
      () => synthesizer.speak(
        any(),
        voice: any(named: 'voice'),
        speed: any(named: 'speed'),
      ),
    ).thenReturn(true);
    when(() => synthesizer.read(any())).thenReturn(0);
    when(() => recognizer.feed(any(), 480)).thenReturn(true);
    when(() => recognizer.pending).thenReturn(0);
    when(() => device.read(any(), any(), 480)).thenAnswer((invocation) {
      if (available <= 0) return false;
      available--;
      final capture = invocation.positionalArguments.first as Pointer<Float>;
      final render = invocation.positionalArguments[1] as Pointer<Float>;
      capture.asTypedList(480).fillRange(0, 480, amplitude);
      render.asTypedList(480).fillRange(0, 480, speaker);
      return true;
    });
    loop = AudioLoop(
      configuration,
      arena,
      events,
      device,
      recognizer,
      synthesizer,
      EchoPolicy.filteredHandsFree(
        EchoFilter(
          (render, capture, delay) {
            expect(delay, 30);
            echoFrames++;
            return true;
          },
          () {
            resets++;
            return resetSucceeds;
          },
          () => probability,
        ),
      ),
      watchdog: watchdog,
    );
  });
  tearDown(() {
    loop.dispose();
    arena.releaseAll();
  });

  void captureFrames(int count, double level) {
    amplitude = level;
    available = count;
    while (available > 0) {
      loop.tick();
    }
  }

  test('bounded batches still feed echo while muted', () {
    expect(
      loop.mute(const Mute(muted: true, generation: 3)),
      isA<MuteApplied>(),
    );
    verify(() => device.setMuted(muted: true)).called(1);
    verify(recognizer.reset).called(1);
    expect(
      loop.mute(const Mute(muted: false, generation: 2)),
      isA<MuteFailed>(),
    );
    available = 10;
    loop.tick();
    expect(echoFrames, 8);
    loop.tick();
    expect(echoFrames, 10);
    verifyNever(() => recognizer.feed(any(), any()));
    verifyNever(recognizer.next);
  });

  test('meter uses cleaned input and the current capture generation', () {
    loop.mute(const Mute(muted: false, generation: 4));
    available = 10;
    amplitude = 0.25;
    loop
      ..tick()
      ..tick();
    verify(() => recognizer.feed(any(), 480)).called(10);
    final meter =
        verify(
              () => events.emit(captureAny(that: isA<MicLevel>())),
            ).captured.single
            as MicLevel;
    expect(meter.level, 0.25);
    expect(meter.sessionId, 7);
    expect(meter.generation, 4);
  });

  test('the meter shows quiet syllables between display updates', () {
    captureFrames(2, 0.005);
    captureFrames(8, 0);
    captureFrames(10, 0);
    final levels = verify(
      () => events.emit(captureAny(that: isA<MicLevel>())),
    ).captured.cast<MicLevel>();
    expect(levels.map((m) => m.level), [closeTo(.005, .00001), 0]);
    verifyNever(() => events.emit(any(that: isA<SpeechOnset>())));
  });

  test('monitoring keeps the most recent 400 ms in order for quiet speech', () {
    final samples = <double>[];
    when(() => recognizer.feed(any(), 480)).thenAnswer((call) {
      samples.add((call.positionalArguments.first as Pointer<Float>)[0]);
      return true;
    });
    loop.speak(const Speak(1, 'reply', output: tilly));
    captureFrames(20, .0001);
    captureFrames(38, .0002);
    probability = .9;
    captureFrames(2, .002);
    expect(samples, isEmpty);
    expect(echoFrames, 60);
    verify(() => events.emit(any(that: isA<MicLevel>()))).called(6);
    captureFrames(1, .003);
    expect(samples, hasLength(41));
    expect(samples.take(38), everyElement(closeTo(.0002, .00001)));
    expect(samples.skip(38).take(2), everyElement(closeTo(.002, .00001)));
    expect(samples.last, closeTo(.003, .00001));
    probability = 0;
    captureFrames(201, .0003);
    expect(samples, hasLength(241));
    verifyNever(synthesizer.cancel);
    loop.interrupt(1);
    captureFrames(1, .004);
    expect(samples, hasLength(243));
    expect(samples.last, closeTo(.004, .00001));
  });

  test('quiet interruption spans a breath and yields one final', () {
    loop.speak(const Speak(4, 'reply', output: tilly));
    probability = .9;
    captureFrames(8, .002);
    probability = 0;
    captureFrames(50, 0);
    probability = .9;
    captureFrames(8, .002);
    probability = 0;
    captureFrames(160, 0);
    verify(() => recognizer.feed(any(), 480)).called(226);
    verifyNever(synthesizer.cancel);
    verifyNever(() => events.emit(any(that: isA<UtteranceEvent>())));
    final words = <Recognition?>[
      const Recognition('check', complete: false),
      const Recognition('check the report', complete: true),
      null,
    ];
    when(recognizer.next).thenAnswer((_) => words.removeAt(0));
    loop.tick();
    final emitted = verify(
      () => events.emit(captureAny()),
    ).captured.where((e) => e is! MicLevel);
    expect(emitted, [
      isA<SpeechOnset>(),
      isA<SpeechConfirmed>(),
      isA<PlaybackInterrupted>().having((e) => e.replyId, 'reply', 4),
      isA<SpeechPartial>(),
      isA<SpeechFinal>().having((e) => e.text, 'text', 'check the report'),
    ]);
    final speech = emitted.whereType<UtteranceEvent>();
    expect(speech.map((e) => e.utteranceId), everyElement(1));
    expect(
      speech.map((e) => e.generation),
      everyElement(configuration.generation),
    );
    verifyNever(recognizer.reset);
  });

  test(
    'faint periodic noise cannot keep waking recognition during playback',
    () {
      probability = .99;
      loop.speak(const Speak(1, 'reply', output: tilly));
      captureFrames(400, .0002);
      verifyNever(() => recognizer.feed(any(), 480));
      verifyNever(synthesizer.cancel);
      verifyNever(() => events.emit(any(that: isA<SpeechOnset>())));
      expect(echoFrames, 400);
    },
  );

  test('mute invalidates the rolling microphone history before a new turn', () {
    loop.speak(const Speak(1, 'reply', output: tilly));
    captureFrames(30, .005);
    loop
      ..mute(const Mute(muted: true, generation: 3))
      ..mute(const Mute(muted: false, generation: 4))
      ..interrupt(1);
    captureFrames(1, .004);
    verify(() => recognizer.feed(any(), 480)).called(1);
  });

  test('mute discards the meter window even before it is displayed', () {
    captureFrames(2, .8);
    loop
      ..mute(const Mute(muted: true, generation: 3))
      ..mute(const Mute(muted: false, generation: 4));
    captureFrames(10, 0);
    final level =
        verify(
              () => events.emit(captureAny(that: isA<MicLevel>())),
            ).captured.single
            as MicLevel;
    expect(level.level, 0);
    expect(level.generation, 4);
  });

  test('loud typing wakes recognition without interrupting the reply', () {
    loop.speak(const Speak(5, 'hello', output: tilly));
    for (var i = 0; i < 8; i++) {
      captureFrames(4, .1);
      captureFrames(6, 0);
    }
    verify(() => recognizer.feed(any(), 480)).called(80);
    verifyNever(() => events.emit(any(that: isA<UtteranceEvent>())));
    verifyNever(synthesizer.cancel);
    verifyNever(device.flush);
  });

  test('voice-like noise and punctuation leave playback intact', () {
    loop.speak(const Speak(5, 'hello', output: tilly));
    probability = .98;
    captureFrames(16, .1);
    final words = <Recognition?>[
      const Recognition('  ', complete: false),
      const Recognition('...', complete: false),
      const Recognition(' — ? ', complete: true),
      null,
    ];
    when(recognizer.next).thenAnswer((_) => words.removeAt(0));
    loop.tick();
    final emitted = verify(
      () => events.emit(captureAny()),
    ).captured.where((event) => event is! MicLevel);
    expect(emitted, [isA<SpeechOnset>()]);
    verifyNever(device.flush);
    verifyNever(synthesizer.cancel);
    verifyNever(converter.dispose);
  });

  test('the first recognized word stops playback exactly once', () {
    loop.speak(const Speak(5, 'hello', output: tilly));
    probability = .95;
    captureFrames(3, .1);
    verifyNever(device.flush);
    verifyNever(synthesizer.cancel);
    final words = <Recognition?>[
      const Recognition(' I', complete: false),
      null,
      const Recognition(' I think', complete: false),
      const Recognition('I think so.', complete: true),
      null,
    ];
    when(recognizer.next).thenAnswer((_) => words.removeAt(0));
    loop.tick();
    verify(device.flush).called(1);
    verify(synthesizer.cancel).called(1);
    verify(converter.dispose).called(1);
    captureFrames(5, .1);
    final emitted = verify(() => events.emit(captureAny())).captured;
    expect(emitted, [
      isA<SpeechOnset>(),
      isA<SpeechConfirmed>(),
      isA<PlaybackInterrupted>().having((e) => e.replyId, 'reply', 5),
      isA<SpeechPartial>().having((e) => e.text, 'text', 'I'),
      isA<SpeechPartial>(),
      isA<SpeechFinal>(),
    ]);
    verifyNever(device.flush);
  });

  test('a single digit in a final is enough without a partial or onset', () {
    loop.speak(const Speak(7, 'choose', output: tilly));
    final words = <Recognition?>[
      const Recognition(' 2. ', complete: true),
      null,
    ];
    when(recognizer.next).thenAnswer((_) => words.removeAt(0));
    loop.tick();
    final emitted = verify(() => events.emit(captureAny())).captured;
    expect(emitted, [
      isA<SpeechOnset>(),
      isA<SpeechConfirmed>(),
      isA<PlaybackInterrupted>().having((e) => e.replyId, 'reply', 7),
      isA<SpeechFinal>().having((e) => e.text, 'text', '2.'),
    ]);
  });

  test('quiet after noise rearms interruption without resetting ASR', () {
    probability = .9;
    captureFrames(3, 0.1);
    captureFrames(199, 0);
    captureFrames(3, 0.1);
    captureFrames(199, 0);
    loop.speak(const Speak(9, 'reply', output: tilly));
    captureFrames(1, 0);
    captureFrames(2, 0.1);
    verifyNever(synthesizer.cancel);
    captureFrames(1, 0.1);
    final words = <Recognition?>[
      const Recognition('hi', complete: true),
      null,
    ];
    when(recognizer.next).thenAnswer((_) => words.removeAt(0));
    loop.tick();
    final emitted = verify(
      () => events.emit(captureAny()),
    ).captured.where((e) => e is! MicLevel);
    expect(emitted, [
      isA<SpeechOnset>().having((e) => e.utteranceId, 'utterance', 1),
      isA<SpeechOnset>().having((e) => e.utteranceId, 'utterance', 2),
      isA<SpeechConfirmed>().having((e) => e.utteranceId, 'utterance', 2),
      isA<PlaybackInterrupted>().having((e) => e.replyId, 'reply', 9),
      isA<SpeechFinal>().having((e) => e.utteranceId, 'utterance', 2),
    ]);
    expect(
      emitted.whereType<CaptureEvent>().map((e) => e.generation),
      everyElement(configuration.generation),
    );
    verify(synthesizer.cancel).called(1);
    verifyNever(recognizer.reset);
    verify(() => recognizer.feed(any(), 480)).called(408);
  });

  test('only a draining speech backlog reports progress', () {
    probability = .9;
    when(() => recognizer.pending).thenReturn(150);
    captureFrames(10, .1);
    captureFrames(200, 0);
    when(() => recognizer.pending).thenReturn(165);
    captureFrames(10, 0);
    final delayed =
        verify(
              () => events.emit(captureAny(that: isA<SpeechDelayed>())),
            ).captured.single
            as SpeechDelayed;
    expect(delayed.sessionId, configuration.sessionId);
    expect(delayed.generation, configuration.generation);
    expect(delayed.utteranceId, 1);
    verifyNever(() => events.emit(any(that: isA<SpeechProgress>())));

    when(() => recognizer.pending).thenReturn(80);
    captureFrames(10, 0);
    final progress =
        verify(
              () => events.emit(captureAny(that: isA<SpeechProgress>())),
            ).captured.single
            as SpeechProgress;
    expect(progress.sessionId, configuration.sessionId);
    expect(progress.generation, configuration.generation);
    expect(progress.utteranceId, 1);

    when(() => recognizer.pending).thenReturn(0);
    captureFrames(10, 0);
    verifyNever(() => events.emit(any(that: isA<SpeechProgress>())));
  });

  test('a new utterance never inherits progress from a muted one', () {
    probability = .9;
    when(() => recognizer.pending).thenReturn(150);
    captureFrames(10, .1);
    loop
      ..mute(const Mute(muted: true, generation: 3))
      ..mute(const Mute(muted: false, generation: 4));
    when(() => recognizer.pending).thenReturn(0);
    captureFrames(10, .1);
    verifyNever(() => events.emit(any(that: isA<SpeechProgress>())));
  });

  test('a delayed transcript keeps its onset across extended quiet', () {
    probability = .9;
    captureFrames(3, 0.1);
    captureFrames(240, 0);
    final words = <Recognition?>[
      const Recognition('hello', complete: false),
      const Recognition('hello there', complete: true),
      null,
    ];
    when(recognizer.next).thenAnswer((_) => words.removeAt(0));
    loop.tick();
    final utterances = verify(
      () => events.emit(captureAny()),
    ).captured.whereType<UtteranceEvent>();
    expect(utterances, [
      isA<SpeechOnset>(),
      isA<SpeechConfirmed>(),
      isA<SpeechPartial>(),
      isA<SpeechFinal>(),
    ]);
    expect(utterances.map((e) => e.utteranceId), everyElement(1));
    verifyNever(recognizer.reset);
  });

  test('capture starts a fresh onset window after each mute generation', () {
    probability = .9;
    amplitude = 0.1;
    available = 2;
    loop
      ..tick()
      ..mute(const Mute(muted: true, generation: 3))
      ..mute(const Mute(muted: false, generation: 4));
    available = 2;
    loop.tick();
    verifyNever(() => events.emit(any()));
    available = 6;
    loop.tick();
    final onset =
        verify(() => events.emit(captureAny())).captured.single as SpeechOnset;
    expect(onset.generation, 4);
    expect(onset.utteranceId, 1);
    available = 2;
    loop.tick();
    verify(() => events.emit(any(that: isA<MicLevel>()))).called(1);
  });

  test('effects contribute to echo monitoring and survive speech onset', () {
    speaker = 0.5;
    captureFrames(50, .02);
    expect(echoFrames, 50);
    verifyNever(() => recognizer.feed(any(), 480));
    verifyNever(() => events.emit(any(that: isA<SpeechOnset>())));

    probability = .9;
    captureFrames(3, .005);
    verify(() => recognizer.feed(any(), 480)).called(41);
    captureFrames(5, .25);
    verify(() => events.emit(any(that: isA<SpeechOnset>()))).called(1);
    verifyNever(device.flush);
    verifyNever(synthesizer.cancel);
    verifyNever(() => events.emit(any(that: isA<PlaybackEvent>())));
  });

  test(
    'speaker energy raises the onset threshold while playback continues',
    () {
      speaker = 0.5;
      amplitude = 0.1;
      available = 6;
      loop
        ..speak(const Speak(4, 'playing', output: tilly))
        ..tick();
      amplitude = 0.25;
      available = 4;
      loop.tick();
      verifyNever(() => recognizer.feed(any(), 480));
      verifyNever(synthesizer.cancel);
      available = 1;
      loop.tick();
      verify(() => recognizer.feed(any(), 480)).called(11);
      verifyNever(synthesizer.cancel);
      verifyNever(() => events.emit(any(that: isA<SpeechConfirmed>())));
    },
  );

  test('uses one utterance id through partial and final, then advances', () {
    final words = <Recognition?>[
      const Recognition(' one', complete: false),
      const Recognition(' one ', complete: true),
      const Recognition('  ', complete: true),
      const Recognition('two', complete: true),
      null,
    ];
    when(recognizer.next).thenAnswer((_) => words.removeAt(0));
    loop.tick();
    final emitted = verify(
      () => events.emit(captureAny()),
    ).captured.cast<UtteranceEvent>();
    expect(emitted.map((event) => event.utteranceId), [1, 1, 1, 1, 2, 2, 2]);
    expect(emitted.whereType<SpeechFinal>().map((e) => e.text), ['one', 'two']);
  });

  test('without echo cancellation capture is explicit and ends on final', () {
    loop.dispose();
    loop = AudioLoop(
      configuration,
      arena,
      events,
      device,
      recognizer,
      synthesizer,
      const EchoPolicy.unfilteredTalk(),
      watchdog: watchdog,
    );
    expect(loop.handsFree, isFalse);
    available = 1;
    loop.tick();
    verifyNever(recognizer.next);
    loop
      ..speak(const Speak(4, 'hi', output: tilly))
      ..mute(const Mute(muted: false, generation: 3));
    verify(synthesizer.cancel).called(1);
    expect(
      loop.speak(const Speak(5, 'hi', output: tilly)),
      isA<SpeakFailed>(),
    );
    available = 1;
    amplitude = .05;
    when(recognizer.next).thenReturn(const Recognition('ok', complete: true));
    loop
      ..tick()
      ..tick();
    verify(() => device.setMuted(muted: true)).called(1);
    verify(() => recognizer.feed(any(), 480)).called(1);
    verify(recognizer.next).called(1);
  });

  test('waits for device drain and retains a partially written buffer', () {
    final chunks = [100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(200);
    when(() => device.write(any(), 200)).thenReturn(120);
    when(() => device.write(any(), 80)).thenReturn(80);
    loop
      ..speak(const Speak(4, 'hi', output: tilly))
      ..interrupt(3)
      ..tick();
    verifyNever(() => events.emit(any()));
    levels
      ..position = 480
      ..queued = 80;
    loop.tick();
    verify(() => events.emit(any(that: isA<PlaybackStarted>()))).called(1);
    verify(() => device.write(any(), 80)).called(1);
    loop.tick();
    verifyNever(converter.dispose);
    levels.queued = 0;
    loop.tick();
    verify(() => events.emit(any(that: isA<PlaybackFinished>()))).called(1);
    verify(converter.dispose).called(1);
  });

  test('a short reply drains before the device clock is published', () {
    final chunks = [100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(200);
    when(() => device.write(any(), 200)).thenReturn(200);
    loop
      ..speak(const Speak(9, 'hi', output: tilly))
      ..tick();
    levels.queued = 200;
    loop.tick();
    verifyNever(() => events.emit(any()));
    levels.queued = 0;
    loop
      ..tick()
      ..tick()
      ..interrupt(9);
    final emitted = verify(() => events.emit(captureAny())).captured;
    expect(emitted, [isA<PlaybackStarted>(), isA<PlaybackFinished>()]);
    expect(emitted.cast<PlaybackEvent>().map((e) => e.replyId), [9, 9]);
    verifyNever(synthesizer.cancel);
    verify(converter.dispose).called(1);
  });

  test('silence and a prior flush cannot start the replacement reply', () {
    final chunks = [100, -1, 100, 100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(200);
    when(() => device.write(any(), 200)).thenReturn(200);
    when(() => device.write(any(), 400)).thenReturn(400);
    loop
      ..speak(const Speak(4, 'old', output: tilly))
      ..tick()
      ..speak(const Speak(5, 'new', output: tilly))
      ..tick();
    levels
      ..position = 480
      ..queued = 600;
    loop.tick();
    levels
      ..position = 960
      ..queued = 400;
    loop.tick();
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackInterrupted>().having((e) => e.replyId, 'reply', 4),
    ]);
    levels.queued = 399;
    loop.tick();
    levels.queued = 0;
    loop.tick();
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackStarted>().having((e) => e.replyId, 'reply', 5),
      isA<PlaybackFinished>().having((e) => e.replyId, 'reply', 5),
    ]);
  });

  test('empty synthesis finishes without reporting audible playback', () {
    when(() => synthesizer.read(any())).thenReturn(-1);
    loop
      ..speak(const Speak(4, 'hi', output: tilly))
      ..tick()
      ..tick();
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackFinished>(),
    ]);
    verify(converter.dispose).called(1);
  });

  test('buffers before playback and rebuilds the reserve after a gap', () {
    final chunks = [100, 0, 100, 0, 100, 0, 100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(7680);
    when(() => device.write(any(), 15360)).thenReturn(15360);
    loop
      ..speak(const Speak(1, 'reply', output: tilly))
      ..tick();
    verifyNever(() => device.write(any(), any()));
    loop.tick();
    verify(() => device.write(any(), 15360)).called(1);
    verifyNever(() => events.emit(any()));
    loop.tick();
    verifyNever(() => device.write(any(), any()));
    loop
      ..tick()
      ..tick();
    verify(() => device.write(any(), 15360)).called(1);
    final messages = verify(() => events.emit(captureAny())).captured;
    expect(messages, [isA<PlaybackStarted>(), isA<PlaybackFinished>()]);
  });

  test('a new sentence keeps feeding a playing reply immediately', () {
    final chunks = [100, 100, -1, 0, 100, 0, 100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(7680);
    when(() => device.write(any(), any())).thenAnswer(
      (call) => call.positionalArguments[1] as int,
    );
    loop
      ..speak(const Speak(5, 'One. Two.', output: tilly))
      ..tick();
    verify(() => device.write(any(), 15360)).called(1);

    levels
      ..position = 14400
      ..queued = 960;
    loop.tick();
    verify(() => device.write(any(), 7680)).called(1);

    levels
      ..position = 22560
      ..queued = 480;
    loop.tick();
    verify(() => device.write(any(), 7680)).called(1);
    levels.queued = 0;
    loop.tick();
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackStarted>(),
      isA<PlaybackFinished>(),
    ]);
  });

  test('a slow start builds a reserve across sentence boundaries', () {
    final chunks = [
      100,
      0,
      100,
      -1,
      100,
      0,
      100,
      100,
      100,
      100,
      100,
      0,
      -1,
    ];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(7680);
    when(() => device.write(any(), any())).thenAnswer(
      (call) => call.positionalArguments[1] as int,
    );
    loop
      ..speak(const Speak(6, 'One. Two.', output: tilly))
      ..tick();
    levels.position = 24000;
    loop.tick();
    verifyNever(() => device.write(any(), any()));

    levels.position = 48000;
    loop.tick();
    verifyNever(() => device.write(any(), any()));
    levels.position = 57600;
    loop.tick();
    verifyInOrder([
      () => device.write(any(), 15360),
      () => device.write(any(), 46080),
    ]);
    loop
      ..tick()
      ..tick();
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackStarted>(),
      isA<PlaybackFinished>(),
    ]);
  });

  test('renders one sentence ahead without reordering or restarting', () {
    final chunks = [1, -1, 2, -1, 3, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), any(), any(), 8192)).thenAnswer((call) {
      final output = call.positionalArguments[2] as Pointer<Float>;
      output[0] = (call.positionalArguments[1] as int).toDouble();
      return 1;
    });
    final samples = <double>[];
    when(() => device.write(any(), 1)).thenReturn(0);
    loop
      ..speak(
        const Speak(
          7,
          'First. Second. Third.',
          output: SpeechOutput(voice: 'tilly', speed: 2),
        ),
      )
      ..tick()
      ..tick();
    verifyInOrder([
      () => synthesizer.speak('First.', voice: 'tilly', speed: 2),
      () => synthesizer.speak('Second.', voice: 'tilly', speed: 2),
    ]);
    verifyNever(() => synthesizer.speak('Third.', voice: 'tilly', speed: 2));
    verifyNever(() => events.emit(any()));
    when(() => device.write(any(), 1)).thenAnswer((call) {
      samples.add((call.positionalArguments.first as Pointer<Float>)[0]);
      return 1;
    });
    loop.tick();
    expect(samples, [1, 2]);
    levels.queued = 1;
    loop.tick();
    verify(
      () => synthesizer.speak('Third.', voice: 'tilly', speed: 2),
    ).called(1);
    expect(samples, [1, 2, 3]);
    loop.tick();
    verifyNever(converter.dispose);
    levels.queued = 0;
    loop.tick();
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackStarted>().having((event) => event.replyId, 'reply', 7),
      isA<PlaybackFinished>().having((event) => event.replyId, 'reply', 7),
    ]);
    verify(converter.dispose).called(1);
  });

  test('an interruption discards the prefetched sentence and the script', () {
    final chunks = [1, -1, 2, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), any(), any(), 8192)).thenReturn(80);
    when(() => device.write(any(), 80)).thenReturn(40);
    loop
      ..speak(const Speak(2, 'First. Second. Third.', output: tilly))
      ..tick()
      ..interrupt(2)
      ..tick();
    verify(
      () => synthesizer.speak('Second.', voice: 'tilly', speed: 1),
    ).called(1);
    verifyNever(() => synthesizer.speak('Third.', voice: 'tilly', speed: 1));
    verify(() => device.write(any(), any())).called(1);
    verify(synthesizer.cancel).called(1);
    verify(device.flush).called(1);
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackInterrupted>(),
    ]);
  });

  test(
    'a rejected continuation interrupts the reply instead of skipping it',
    () {
      when(
        () => synthesizer.speak('Second.', voice: 'tilly', speed: 1),
      ).thenReturn(false);
      when(() => synthesizer.read(any())).thenReturn(-1);
      loop
        ..speak(const Speak(6, 'First. Second. Third.', output: tilly))
        ..tick()
        ..tick();
      verifyNever(() => synthesizer.speak('Third.', voice: 'tilly', speed: 1));
      verify(converter.dispose).called(1);
      verify(synthesizer.cancel).called(1);
      expect(verify(() => events.emit(captureAny())).captured, [
        isA<PlaybackInterrupted>(),
      ]);
    },
  );

  test('a slow producer can finish the sentence before its first sound', () {
    final chunks = [100, 0, 100, 0, 100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(7680);
    when(() => device.write(any(), 23040)).thenReturn(23040);
    loop
      ..speak(const Speak(8, 'reply', output: tilly))
      ..tick();
    levels.position = 24000;
    loop.tick();
    verifyNever(() => device.write(any(), any()));
    levels.position = 48000;
    loop
      ..tick()
      ..tick();
    verify(() => device.write(any(), 23040)).called(1);
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackStarted>(),
      isA<PlaybackFinished>(),
    ]);
  });

  test('a full sentence buffer stops reading until the device catches up', () {
    when(() => synthesizer.read(any())).thenReturn(100);
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(8000);
    when(() => device.write(any(), any())).thenReturn(0);
    loop.speak(const Speak(3, 'reply', output: tilly));
    for (var i = 0; i < 20; i++) {
      loop.tick();
    }
    verify(() => synthesizer.read(any())).called(60);
    when(() => device.write(any(), 480000)).thenReturn(480000);
    loop.tick();
    verifyNever(() => synthesizer.read(any()));
    when(() => synthesizer.read(any())).thenReturn(-1);
    loop
      ..tick()
      ..tick();
    verify(() => synthesizer.read(any())).called(1);
    verify(() => events.emit(any(that: isA<PlaybackFinished>()))).called(1);
  });

  test('interrupting before the first sound discards all prepared samples', () {
    final chunks = [100, 0, 100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(200);
    when(() => device.write(any(), 200)).thenReturn(200);
    loop
      ..speak(const Speak(1, 'old', output: tilly))
      ..tick()
      ..interrupt(1)
      ..speak(const Speak(2, 'new', output: tilly))
      ..tick()
      ..tick();
    verify(() => device.write(any(), 200)).called(1);
    verify(synthesizer.cancel).called(1);
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackInterrupted>().having((e) => e.replyId, 'reply', 1),
      isA<PlaybackStarted>().having((e) => e.replyId, 'reply', 2),
      isA<PlaybackFinished>().having((e) => e.replyId, 'reply', 2),
    ]);
  });

  test('interruption during drain cannot finish or restart the old reply', () {
    final chunks = [100, -1];
    when(() => synthesizer.read(any())).thenAnswer((_) => chunks.removeAt(0));
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(200);
    when(() => device.write(any(), 200)).thenReturn(200);
    loop
      ..speak(const Speak(4, 'old', output: tilly))
      ..tick();
    levels.queued = 200;
    loop
      ..tick()
      ..interrupt(4);
    levels
      ..position = 480
      ..queued = 0;
    loop.tick();
    expect(verify(() => events.emit(captureAny())).captured, [
      isA<PlaybackInterrupted>(),
    ]);
    verify(device.flush).called(1);
    verify(converter.dispose).called(1);
  });

  test('a failed resampler is released on shutdown', () {
    when(() => synthesizer.read(any())).thenReturn(100);
    when(() => converter.convert(any(), 100, any(), 8192)).thenReturn(-1);
    loop.speak(const Speak(4, 'hi', output: tilly));
    expect(loop.tick, throwsStateError);
    loop.dispose();
    verify(converter.dispose).called(1);
    verify(synthesizer.cancel).called(1);
    verifyNever(() => device.write(any(), any()));
  });

  test('cancel flushes the matching output once', () {
    loop
      ..speak(const Speak(5, 'hi', output: tilly))
      ..interrupt(5)
      ..interrupt(5);
    verify(synthesizer.cancel).called(1);
    verify(device.flush).called(1);
  });

  test('rejects empty and backpressured requests without leaking', () {
    expect(loop.speak(const Speak(2, ' ', output: tilly)), isA<SpeakFailed>());
    when(
      () => synthesizer.speak('hi', voice: 'tilly', speed: 1),
    ).thenReturn(false);
    expect(
      loop.speak(const Speak(3, 'hi', output: tilly)),
      isA<SpeakFailed>(),
    );
    verify(converter.dispose).called(1);
  });

  test(
    'a capture gap discards the interrupted phrase and waits for a pause',
    () {
      probability = .9;
      captureFrames(3, .1);
      levels.lost_frames = 120;
      captureFrames(12, .1);
      captureFrames(55, 0);
      verify(device.discardCapture).called(1);
      expect(resets, 1);
      verify(recognizer.reset).called(1);
      verify(() => recognizer.feed(any(), 480)).called(3);
      verify(recognizer.next).called(1);
      verifyNever(() => events.emit(any(that: isA<CaptureResumed>())));
      captureFrames(1, 0);
      captureFrames(3, .2);
      final words = <Recognition?>[
        const Recognition('fresh', complete: true),
        null,
      ];
      when(recognizer.next).thenAnswer((_) => words.removeAt(0));
      loop.tick();
      final eventsAfterGap = verify(
        () => events.emit(captureAny()),
      ).captured.where((event) => event is! MicLevel);
      expect(eventsAfterGap, [
        isA<SpeechOnset>(),
        isA<CaptureInterrupted>().having(
          (e) => e.throughUtterance,
          'closed through',
          1,
        ),
        isA<CaptureResumed>(),
        isA<SpeechOnset>().having((e) => e.utteranceId, 'utterance', 2),
        isA<SpeechConfirmed>().having((e) => e.utteranceId, 'utterance', 2),
        isA<SpeechFinal>().having((e) => e.text, 'text', 'fresh'),
      ]);
      verify(() => recognizer.feed(any(), 480)).called(3);
      expect(resets, 1);
    },
  );

  test('consecutive gaps reset alignment but announce one interruption', () {
    levels.lost_frames = 1;
    captureFrames(35, 0);
    levels.lost_frames = 2;
    captureFrames(35, 0);
    expect(resets, 2);
    verify(device.discardCapture).called(2);
    verify(recognizer.reset).called(1);
    verify(() => events.emit(any(that: isA<CaptureInterrupted>()))).called(1);
    verifyNever(recognizer.next);
    captureFrames(21, 0);
    verify(() => events.emit(any(that: isA<CaptureResumed>()))).called(1);
  });

  test('muted capture stays muted when its reference is lost', () {
    loop.mute(const Mute(muted: true, generation: 3));
    levels.lost_frames = 480;
    captureFrames(80, .1);
    verifyNever(() => device.setMuted(muted: false));
    verifyNever(() => recognizer.feed(any(), any()));
    verifyNever(() => events.emit(any()));
    expect(resets, 1);
  });

  test('a failed echo reset prevents raw audio delivery', () {
    resetSucceeds = false;
    levels.lost_frames = 1;
    available = 1;
    expect(loop.tick, throwsStateError);
    verifyNever(() => recognizer.feed(any(), any()));
    verifyNever(recognizer.next);
  });

  test('a disconnected device still reports a terminal error', () {
    when(device.refresh).thenReturn(false);
    expect(loop.tick, throwsStateError);
  });

  test(
    'recognition backlog leaves playback and metering live while draining',
    () {
      loop.speak(const Speak(1, 'reply', output: tilly));
      probability = .9;
      when(() => recognizer.pending).thenReturn(300);
      when(() => recognizer.feed(any(), 480)).thenReturn(false);
      captureFrames(3, .005);
      captureFrames(67, 0);
      verify(() => recognizer.feed(any(), 480)).called(1);
      verifyNever(recognizer.next);
      verify(recognizer.reset).called(1);
      verifyNever(device.discardCapture);
      verifyNever(synthesizer.cancel);
      verify(() => synthesizer.read(any())).called(greaterThan(1));
      expect(resets, 0);
      expect(echoFrames, 70);
      final updates = verify(() => events.emit(captureAny())).captured;
      expect(updates.first, isA<CaptureInterrupted>());
      expect(updates.skip(1), everyElement(isA<MicLevel>()));
      expect(updates.whereType<MicLevel>(), hasLength(6));
      when(() => recognizer.pending).thenReturn(0);
      when(() => recognizer.feed(any(), 480)).thenReturn(true);
      captureFrames(1, 0);
      verify(() => events.emit(any(that: isA<CaptureResumed>()))).called(1);
      captureFrames(3, .005);
      verify(() => recognizer.feed(any(), 480)).called(3);
    },
  );

  test('muting during recovery cancels automatic resumption', () {
    levels.lost_frames = 42;
    loop
      ..tick()
      ..mute(const Mute(muted: true, generation: 3));
    captureFrames(80, 0);
    verifyNever(() => events.emit(any(that: isA<CaptureResumed>())));
    verifyNever(() => recognizer.feed(any(), any()));
    loop.mute(const Mute(muted: false, generation: 4));
    probability = .9;
    captureFrames(3, .1);
    verify(
      () => events.emit(
        any(
          that: isA<SpeechOnset>().having((e) => e.generation, 'generation', 4),
        ),
      ),
    ).called(1);
  });

  test('initial silence costs no inference and keeps the meter live', () {
    captureFrames(300, 0);
    verifyNever(() => recognizer.feed(any(), 480));
    verify(() => events.emit(any(that: isA<MicLevel>()))).called(30);
    expect(echoFrames, 300);
    captureFrames(1, .000001);
    verify(() => recognizer.feed(any(), 480)).called(1);
  });

  test('silence preserves endpointing and the next faint onset', () {
    captureFrames(1, .02);
    captureFrames(300, 0);
    verify(() => recognizer.feed(any(), 480)).called(201);
    captureFrames(1, .000001);
    verify(() => recognizer.feed(any(), 480)).called(1);
  });

  test('unmuting never forwards a previous endpointing tail', () {
    captureFrames(1, .02);
    verify(() => recognizer.feed(any(), 480)).called(1);
    loop
      ..mute(const Mute(muted: true, generation: 3))
      ..mute(const Mute(muted: false, generation: 4));
    captureFrames(100, 0);
    verifyNever(() => recognizer.feed(any(), 480));
    captureFrames(1, .000001);
    verify(() => recognizer.feed(any(), 480)).called(1);
  });

  test('manual Talk recovers without enabling hands-free capture', () {
    loop.dispose();
    loop = AudioLoop(
      configuration,
      arena,
      events,
      device,
      recognizer,
      synthesizer,
      const EchoPolicy.unfilteredTalk(),
      watchdog: watchdog,
    );
    levels.lost_frames = 1;
    loop.tick();
    verifyNever(() => events.emit(any()));
    loop.mute(const Mute(muted: false, generation: 3));
    levels.lost_frames = 2;
    captureFrames(56, 0);
    expect(
      loop.speak(const Speak(2, 'unsafe', output: tilly)),
      isA<SpeakFailed>(),
    );
    verify(() => events.emit(any(that: isA<CaptureResumed>()))).called(1);
    verifyNever(() => device.setMuted(muted: true));
  });

  test('stalled callbacks fail even if the device reports started', () {
    when(() => watchdog.elapsed).thenReturn(const Duration(seconds: 3));
    levels.timestamp_ns = 1000;
    loop.tick();
    levels.timestamp_ns = 1100;
    loop.tick();
    verify(watchdog.start).called(1);
    verify(watchdog.reset).called(2);
    expect(loop.tick, throwsStateError);
    loop.dispose();
    verify(watchdog.stop).called(1);
  });

  test('an echo processing error blocks raw microphone delivery', () {
    loop.dispose();
    loop = AudioLoop(
      configuration,
      arena,
      events,
      device,
      recognizer,
      synthesizer,
      EchoPolicy.filteredHandsFree(
        EchoFilter((_, _, _) => false, () => true, () => 0),
      ),
      watchdog: watchdog,
    );
    available = 1;
    expect(loop.tick, throwsStateError);
    verifyNever(() => recognizer.feed(any(), any()));
  });

  test('Talk mode waits for a final before allowing playback', () {
    loop.dispose();
    loop = AudioLoop(
      configuration,
      arena,
      events,
      device,
      recognizer,
      synthesizer,
      const EchoPolicy.unfilteredTalk(),
      watchdog: watchdog,
    );
    expect(loop.handsFree, isFalse);
    available = 1;
    loop.tick();
    verifyNever(() => recognizer.feed(any(), any()));
    loop.mute(const Mute(muted: false, generation: 3));
    available = 1;
    final responses = <Recognition?>[
      const Recognition('part', complete: false),
      null,
      const Recognition('complete', complete: true),
    ];
    when(recognizer.next).thenAnswer((_) => responses.removeAt(0));
    loop.tick();
    verifyNever(() => device.setMuted(muted: true));
    expect(
      loop.speak(const Speak(2, 'unsafe', output: tilly)),
      isA<SpeakFailed>(),
    );
    available = 1;
    loop.tick();
    verify(() => device.setMuted(muted: true)).called(1);
    expect(
      loop.speak(const Speak(3, 'safe', output: tilly)),
      isA<SpeechQueued>(),
    );
  });
}
