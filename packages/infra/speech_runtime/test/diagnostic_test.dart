import 'dart:async';
import 'dart:ffi';

import 'package:audio_protocol/audio_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:mocktail/mocktail.dart' hide Verify;
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:ptts_dart/ptts_dart.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/speech_runtime.dart';
import 'package:speech_runtime/src/audio_loop.dart';
import 'package:speech_runtime/src/native_speech.dart';
import 'package:speech_runtime/src/requests.dart';
import 'package:speech_runtime/src/speech_worker.dart';
import 'package:test/test.dart';

import 'fixture.dart';

class _Worker extends Mock
    implements IsolateWorker<SpeechRequest<Object>, Object> {}

class _Native extends Mock implements NativeSpeech {}

class _Events extends Mock implements IsolateEventSink {}

class _Recognizer extends Mock implements SpeechRecognizer {}

class _Synthesizer extends Mock implements SpeechSynthesizer {}

class _Device extends Mock implements DuplexDevice {}

class _Converter extends Mock implements Resampler {}

enum _Scenario {
  ready,
  slowRecognition,
  slowSynthesis,
  transfer('Synthetic duplex transfer failed'),
  selfTrigger('self-interruption'),
  lateOutput('Late output'),
  shortTranscript('Unexpected round trip'),
  missingWord('Unexpected round trip'),
  silentAnswer('No audible answer'),
  overflow('Recording buffer full'),
  stalledSynthesis('timed out while answering'),
  stalledRecognition('timed out while recording');

  const _Scenario([this.failure]);

  final String? failure;
}

void main() {
  const request = Verify('offline', libraries, null);
  const prepare = Prepare(configuration);
  const attach = Attach(
    DuplexOpened(
      5,
      adapterPath: 'live',
      inputName: 'USB Mic',
      outputName: 'Headphones',
    ),
  );
  const context = IsolateRequestContext.none;
  late _Native native;
  late _Device device;
  late _Recognizer recognizer;
  late _Synthesizer synthesizer;
  late SpeechHandler handler;
  late Arena arena;

  setUpAll(() {
    registerFallbackValue(Arena());
    registerFallbackValue(request);
    registerFallbackValue(configuration);
    registerFallbackValue(nullptr.cast<Float>());
  });
  setUp(() {
    native = _Native();
    recognizer = _Recognizer();
    synthesizer = _Synthesizer();
    device = _Device();
    when(
      () => native.attach('live', any(), token: attach.endpoint.token),
    ).thenReturn(device);
    arena = Arena();
    handler = SpeechHandler(native: native);
    when(() => native.recognizer(any(), any())).thenReturn(recognizer);
    when(() => native.synthesizer(any(), any())).thenReturn(synthesizer);
    when(
      () => native.device('offline', any(), muted: any(named: 'muted')),
    ).thenReturn(device);
    when(
      () => native.echo('', any()),
    ).thenReturn(EchoFilter((_, _, _) => true, () => true, () => 0));
  });
  tearDown(() => arena.releaseAll());

  group('worker resource lifetime', () {
    test('preparation allocates models without claiming a device', () {
      fakeAsync((time) {
        final result = handler.handle(prepare, context) as Prepared;
        expect(result.handsFree, isTrue);
        verify(() => native.recognizer(configuration, any())).called(1);
        verify(() => native.synthesizer(configuration, any())).called(1);
        verifyNever(() => native.attach('live', any(), token: 5));
        verifyNever(device.start);
        expect(time.periodicTimerCount, 0);
        expect(handler.handle(const Close(), context), isA<SpeechClosed>());
      });
    });

    test('hangup during preparation releases the models exactly once', () {
      var released = 0;
      when(() => native.recognizer(any(), any())).thenAnswer((call) {
        (call.positionalArguments.last as Arena).onReleaseAll(() => released++);
        return recognizer;
      });
      expect(handler.handle(prepare, context), isA<Prepared>());
      expect(handler.handle(prepare, context), isA<PreparationFailed>());
      expect(handler.handle(const Close(), context), isA<SpeechClosed>());
      expect(handler.handle(const Close(), context), isA<SpeechClosed>());
      expect(handler.handle(attach, context), isA<SpeechOpenFailed>());
      expect(released, 1);
    });

    test('failed synthesis setup releases the recognizer', () {
      var released = false;
      when(() => native.recognizer(any(), any())).thenAnswer((call) {
        (call.positionalArguments.last as Arena).onReleaseAll(
          () => released = true,
        );
        return recognizer;
      });
      when(() => native.synthesizer(any(), any())).thenThrow(
        StateError('invalid model'),
      );
      final failed = handler.handle(prepare, context) as PreparationFailed;
      expect(failed.reason, 'invalid model');
      expect(released, isTrue);
      expect(handler.handle(attach, context), isA<SpeechOpenFailed>());
    });

    test('an expired token cannot unmute or start the pump', () {
      when(() => native.attach('live', any(), token: 5)).thenThrow(
        StateError('expired'),
      );
      fakeAsync((time) {
        expect(handler.handle(prepare, context), isA<Prepared>());
        final failed = handler.handle(attach, context) as SpeechOpenFailed;
        expect(failed.reason, 'expired');
        expect(time.periodicTimerCount, 0);
        verifyNever(() => device.setMuted(muted: false));
        expect(handler.handle(prepare, context), isA<Prepared>());
        expect(handler.handle(const Close(), context), isA<SpeechClosed>());
      });
    });

    test('a working filter activates the admitted route exactly once', () {
      final status = arena<bestie_ma_levels>().ref;
      when(device.refresh).thenReturn(true);
      when(() => device.status).thenReturn(status);
      when(() => device.read(any(), any(), 480)).thenReturn(false);
      when(recognizer.next).thenReturn(null);
      fakeAsync((time) {
        expect(handler.handle(prepare, context), isA<Prepared>());
        final result = handler.handle(attach, context) as SpeechOpened;
        expect(result.handsFree, isTrue);
        expect(result.inputName, 'USB Mic');
        expect(result.outputName, 'Headphones');
        expect(handler.handle(attach, context), isA<SpeechOpenFailed>());
        verifyInOrder([
          () => native.attach('live', any(), token: 5),
          () => device.setMuted(muted: false),
        ]);
        verifyNever(device.start);
        time.elapse(const Duration(milliseconds: 15));
        verify(device.refresh).called(3);
        expect(handler.handle(const Close(), context), isA<SpeechClosed>());
        expect(time.periodicTimerCount, 0);
      });
    });

    test('controls address only an attached session', () {
      const mute = Mute(muted: true, generation: 3);
      const speak = Speak(2, 'hello', output: tilly);
      const interrupt = Interrupt(2);
      final converter = _Converter();
      when(() => device.converter(24000)).thenReturn(converter);
      when(() => synthesizer.rate).thenReturn(24000);
      when(
        () => synthesizer.speak('hello', voice: 'tilly', speed: 1),
      ).thenReturn(true);
      expect(handler.handle(prepare, context), isA<Prepared>());
      expect(handler.handle(speak, context), isA<SpeakFailed>());
      expect(handler.handle(attach, context), isA<SpeechOpened>());
      expect(handler.handle(mute, context), isA<MuteApplied>());
      expect(handler.handle(speak, context), isA<SpeechQueued>());
      expect(handler.handle(interrupt, context), isA<PlaybackStopped>());
      verify(device.flush).called(1);
      expect(handler.handle(const Close(), context), isA<SpeechClosed>());
      expect(handler.handle(speak, context), isA<SpeakFailed>());
      expect(handler.handle(mute, context), isA<MuteFailed>());
      expect(handler.handle(interrupt, context), isA<InterruptFailed>());
    });

    test('a missing echo filter always opens muted in Talk mode', () {
      when(() => native.echo('', any())).thenThrow(StateError('missing'));
      final ready = handler.handle(prepare, context) as Prepared;
      expect(ready.handsFree, isFalse);
      final opened = handler.handle(attach, context) as SpeechOpened;
      expect(opened.handsFree, isFalse);
      verify(() => device.setMuted(muted: true)).called(1);
      verifyNever(() => device.setMuted(muted: false));
      expect(handler.handle(const Close(), context), isA<SpeechClosed>());
    });

    test('a muted launch stays muted even with hands-free capability', () {
      const muted = SpeechConfiguration(
        sessionId: 1,
        generation: 1,
        muted: true,
        libraries: libraries,
        models: modelPaths,
      );
      expect(handler.handle(const Prepare(muted), context), isA<Prepared>());
      final opened = handler.handle(attach, context) as SpeechOpened;
      expect(opened.handsFree, isTrue);
      verify(() => device.setMuted(muted: true)).called(1);
      verifyNever(() => device.setMuted(muted: false));
      expect(handler.handle(const Close(), context), isA<SpeechClosed>());
    });
  });

  test(
    'filter failure mid-call halts audio without switching to raw capture',
    () {
      final events = _Events();
      final request = IsolateRequestContext(
        cancellationToken: context.cancellationToken,
        events: events,
      );
      when(() => native.echo('', any())).thenReturn(
        EchoFilter((_, _, _) => false, () => true, () => 0),
      );
      when(device.refresh).thenReturn(true);
      when(() => device.status).thenReturn(arena<bestie_ma_levels>().ref);
      when(() => device.read(any(), any(), 480)).thenReturn(true);
      fakeAsync((time) {
        expect(handler.handle(prepare, request), isA<Prepared>());
        expect(handler.handle(attach, request), isA<SpeechOpened>());
        expect(
          handler.handle(const Mute(muted: false, generation: 3), request),
          isA<MuteApplied>(),
        );
        time.elapse(const Duration(milliseconds: 10));
        expect(time.periodicTimerCount, 0);
        final failure =
            verify(() => events.emit(captureAny())).captured.single
                as SpeechUnavailable;
        expect(failure.reason, contains('Echo cancellation failed'));
        verifyNever(() => recognizer.feed(any(), any()));
        verifyNever(recognizer.next);
        verify(() => native.echo('', any())).called(1);
        expect(
          handler.handle(const Mute(muted: false, generation: 4), request),
          isA<MuteFailed>(),
        );
      });
    },
  );

  test(
    'verification always closes the worker, including a transport failure',
    () async {
      final worker = _Worker();
      when(worker.close).thenAnswer((_) async {});
      when(
        () => worker.send(any()),
      ).thenAnswer((_) async => const IsolateWorkerClosed());
      final runtime = LocalSpeechRuntime.offline(
        adapterPath: 'offline',
        spawn: () => spawnSpeechWorker(
          spawn: ({required commandHandler, debugName}) async =>
              IsolateSpawnSucceeded(worker),
        ),
      );
      expect(
        await runtime.verify(libraries, null),
        isA<SpeechVerificationFailed>(),
      );
      verify(worker.close).called(1);
      final unavailable = LocalSpeechRuntime.offline(
        adapterPath: 'offline',
        spawn: () => spawnSpeechWorker(
          spawn: ({required commandHandler, debugName}) async =>
              const IsolateSpawnFailed(message: 'failed', stackTrace: ''),
        ),
      );
      expect(
        await unavailable.verify(libraries, null),
        isA<SpeechVerificationFailed>().having(
          (e) => e.reason,
          'reason',
          contains('failed'),
        ),
      );
    },
  );

  test('failed transfer aborts without touching the microphone', () async {
    when(() => device.write(any(), 480)).thenReturn(0);
    await expectLater(handler.handle(request, context), throwsStateError);
    verifyNever(device.start);
    verifyNever(() => native.recognizer(any(), any()));
    verifyNever(() => native.synthesizer(any(), any()));
  });

  group('synthetic duplex', () {
    late Pointer<Float> pcm;
    late Pointer<Float> mic;
    var muted = true;
    var frame = 0;
    setUp(() {
      muted = true;
      frame = 0;
      when(
        () => device.setMuted(muted: false),
      ).thenAnswer((_) => muted = false);
      when(() => device.write(any(), 480)).thenAnswer((call) {
        pcm = call.positionalArguments.first as Pointer<Float>;
        return 480;
      });
      when(() => device.transfer(any(), any(), 480)).thenAnswer((call) {
        frame++;
        mic = call.positionalArguments.first as Pointer<Float>;
        final out = call.positionalArguments[1] as Pointer<Float>;
        out.asTypedList(480).setAll(0, pcm.asTypedList(480));
        return true;
      });
      when(() => device.read(any(), any(), 480)).thenAnswer((call) {
        final input = call.positionalArguments.first as Pointer<Float>;
        final reference = call.positionalArguments[1] as Pointer<Float>;
        if (!muted) input.asTypedList(480).setAll(0, mic.asTypedList(480));
        reference.asTypedList(480).setAll(0, pcm.asTypedList(480));
        return true;
      });
    });

    test('a broken capture or reference aborts the fixture', () async {
      when(() => device.read(any(), any(), 480)).thenReturn(true);
      await expectLater(handler.handle(request, context), throwsStateError);
    });

    test('echo processing errors cannot pass verification', () async {
      when(
        () => native.echo('', any()),
      ).thenReturn(EchoFilter((_, _, _) => false, () => true, () => 0));
      await expectLater(handler.handle(request, context), throwsStateError);
    });

    test('uncancelled playback fails the onset check', () async {
      await expectLater(handler.handle(request, context), throwsStateError);
    });

    test('rejects suppression of near-end speech', () async {
      when(() => native.echo('', any())).thenReturn(
        EchoFilter(
          (_, capture, _) {
            capture.asTypedList(480).fillRange(0, 480, 0);
            return true;
          },
          () => true,
          () => 0,
        ),
      );
      await expectLater(handler.handle(request, context), throwsStateError);
    });

    test('rejects a failed processor reset', () async {
      when(() => native.echo('', any())).thenReturn(
        EchoFilter(
          (_, capture, _) {
            capture.asTypedList(480).fillRange(0, 480, 0);
            return true;
          },
          () => false,
          () => 0,
        ),
      );
      await expectLater(handler.handle(request, context), throwsStateError);
    });

    test(
      'headless verification needs no models when no pack is supplied',
      () async {
        when(() => native.echo('', any())).thenReturn(
          EchoFilter(
            (_, capture, _) {
              if (frame <= 500) capture.asTypedList(480).fillRange(0, 480, 0);
              return true;
            },
            () => true,
            () => 0,
          ),
        );
        expect(await handler.handle(request, context), isA<SpeechVerified>());
        verifyNever(device.start);
        verifyNever(() => device.microphoneBlocked);
        verifyNever(() => native.recognizer(any(), any()));
        verifyNever(() => native.synthesizer(any(), any()));
      },
    );

    for (final scenario in _Scenario.values) {
      test('headless duplex with model pack, ${scenario.name}', () {
        final playback = _Device();
        final converter = _Converter();
        final status = arena<bestie_ma_levels>().ref;
        var response = 0;
        var written = 0;
        var interrupted = false;
        var voicedFrames = 0;
        var recognized = false;
        var transferred = false;
        var opened = false;
        when(() => native.device('offline', any(), muted: true)).thenAnswer((
          _,
        ) {
          if (opened) return playback;
          opened = true;
          return device;
        });
        when(() => native.echo('', any())).thenReturn(
          EchoFilter(
            (_, capture, _) {
              if (frame < 501) capture.asTypedList(480).fillRange(0, 480, 0);
              return true;
            },
            () => true,
            () => 0,
          ),
        );
        when(() => playback.status).thenReturn(status);
        when(playback.refresh).thenReturn(true);
        when(() => playback.transfer(any(), any(), 480)).thenAnswer((call) {
          final out = call.positionalArguments[1] as Pointer<Float>;
          final audible =
              response == 4 &&
              written > 0 &&
              scenario != _Scenario.silentAnswer;
          final leaked = interrupted && scenario == _Scenario.lateOutput;
          out.asTypedList(480).fillRange(0, 480, audible || leaked ? 0.1 : 0);
          status
            ..position += 480
            ..timestamp_ns += 10000000;
          if (written == 0) status.silence_frames += 480;
          transferred = true;
          return scenario != _Scenario.transfer;
        });
        when(() => playback.read(any(), any(), 480)).thenAnswer((call) {
          if (!transferred) return false;
          transferred = false;
          final mic = call.positionalArguments.first as Pointer<Float>;
          final trigger = scenario == _Scenario.selfTrigger || written >= 152;
          mic
              .asTypedList(480)
              .fillRange(
                0,
                480,
                response == 3 && trigger ? 0.2 : 0,
              );
          return true;
        });
        var polls = 0;
        when(() => recognizer.pending).thenAnswer((_) {
          if (scenario == _Scenario.stalledRecognition) return 65;
          if (scenario == _Scenario.stalledSynthesis) return ++polls % 2;
          if (scenario != _Scenario.slowRecognition) return 0;
          // The worker drains a chunk every 65 seconds.
          return switch (++polls) {
            <= 6500 => 66,
            <= 13000 => 65,
            _ => 0,
          };
        });
        when(
          () => synthesizer.speak(
            any(),
            voice: any(named: 'voice'),
            speed: any(named: 'speed'),
          ),
        ).thenAnswer((_) {
          response++;
          written = 0;
          return true;
        });
        var chunks = 0;
        var delays = 0;
        when(() => synthesizer.read(any())).thenAnswer((_) {
          if (scenario == _Scenario.stalledSynthesis && response == 4) {
            return 0;
          }
          // Each clip fits the deadline, but their combined time exceeds it.
          if (scenario == _Scenario.slowSynthesis &&
              (response == 1 || response == 4)) {
            if (delays++ < 6500) return 0;
          }
          if (response != 3 &&
              ++chunks >= 21 &&
              scenario != _Scenario.overflow) {
            chunks = 0;
            delays = 0;
            return -1;
          }
          return 480;
        });
        when(() => synthesizer.rate).thenReturn(48000);
        when(() => playback.converter(48000)).thenReturn(converter);
        when(() => converter.convert(any(), 480, any(), 8192)).thenReturn(480);
        var position = -1;
        when(() => playback.write(any(), any())).thenAnswer((_) {
          if (position == status.position) return 0;
          position = status.position;
          written++;
          return 480;
        });
        when(playback.flush).thenAnswer((_) => interrupted = true);
        when(() => recognizer.feed(any(), 480)).thenAnswer((call) {
          final mic = call.positionalArguments.first as Pointer<Float>;
          if (mic[0] > 0) voicedFrames++;
          return true;
        });
        when(recognizer.next).thenAnswer((_) {
          if (voicedFrames < 3 || recognized) return null;
          recognized = true;
          return Recognition(
            switch (scenario) {
              _Scenario.shortTranscript =>
                'the quick brown fox jumps over the lazy dog',
              _Scenario.missingWord =>
                'the brown fox jumps over the lazy dog '
                    'what did the fox jump over',
              _ =>
                'The quick brown fox jumps over the lazy dog. '
                    'What did the fox jump over?',
            },
            complete: true,
          );
        });
        fakeAsync((time) {
          Object? outcome;
          final operation = handler.handle(
            const Verify('offline', libraries, modelPaths),
            context,
          );
          unawaited(
            Future<Object>.value(operation).then<void>(
              (result) {
                outcome = result;
              },
              onError: (Object error) {
                outcome = error;
              },
            ),
          );
          time.elapse(const Duration(minutes: 3));
          if (scenario.failure case final message?) {
            expect(
              outcome,
              isA<StateError>().having(
                (e) => e.message,
                'reason',
                contains(message),
              ),
            );
          } else {
            expect(outcome, isA<SpeechVerified>());
            expect(interrupted, isTrue);
            verify(
              () => synthesizer.speak(
                'The fox jumped over the lazy dog.',
                voice: modelPaths.voice,
                speed: 1,
              ),
            ).called(1);
          }
          verifyNever(playback.start);
        });
      });
    }
  });
}
