import 'dart:async';
import 'dart:ffi';

import 'package:fake_async/fake_async.dart';
import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:mocktail/mocktail.dart' hide Verify;
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:speech_protocol/speech_protocol.dart' hide SpeechModels;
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

class _Models extends Mock implements SpeechModels {}

class _Device extends Mock implements DuplexDevice {}

class _Converter extends Mock implements Resampler {}

enum _Fault {
  none,
  transfer,
  selfTrigger,
  lateOutput,
  shortTranscript,
  overflow,
  timeout,
}

void main() {
  const request = Verify(libraries, null);
  const context = IsolateRequestContext.none;
  late _Native native;
  late _Device device;
  late _Models models;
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
    models = _Models();
    device = _Device();
    when(() => device.microphoneBlocked).thenReturn(false);
    arena = Arena();
    handler = SpeechHandler(native: native);
    when(() => native.models(any(), any())).thenReturn(models);
    when(
      () => native.models(any(), any(), synthesisSeed: 42),
    ).thenReturn(models);
    when(
      () => native.device('', any(), muted: any(named: 'muted')),
    ).thenReturn(device);
    when(
      () => native.echo('', any()),
    ).thenReturn(EchoFilter((_, _, _) => true, () => true, () => 0));
  });
  tearDown(() => arena.releaseAll());

  test('a working echo filter starts capture on an explicit call', () {
    when(device.start).thenReturn(0);
    final opened =
        handler.handle(const Open(configuration), context) as SpeechOpened;
    expect(opened.handsFree, isTrue);
    verify(() => native.device('', any(), muted: false)).called(1);
    expect(handler.handle(const Close(), context), isA<SpeechClosed>());
  });

  test('permission denial keeps the device closed and names the host app', () {
    when(() => device.microphoneBlocked).thenReturn(true);
    final failure =
        handler.handle(const Open(configuration), context) as SpeechOpenFailed;
    expect(failure.reason, contains('terminal or editor'));
    verifyNever(device.start);
    when(() => device.microphoneBlocked).thenReturn(false);
    when(device.start).thenReturn(0);
    expect(
      handler.handle(const Open(configuration), context),
      isA<SpeechOpened>(),
    );
    expect(handler.handle(const Close(), context), isA<SpeechClosed>());
  });

  test('permission denial during device startup gives the same guidance', () {
    when(device.start).thenReturn(DuplexDevice.accessDenied);
    final failure =
        handler.handle(const Open(configuration), context) as SpeechOpenFailed;
    expect(failure.reason, contains('terminal or editor'));
  });

  test('a device startup failure suggests checking permission', () {
    when(() => native.echo('', any())).thenThrow(StateError('unavailable'));
    when(device.start).thenReturn(-1);
    final failure =
        handler.handle(const Open(configuration), context) as SpeechOpenFailed;
    expect(failure.reason, contains('permission'));
    verify(() => native.device('', any(), muted: true)).called(1);
  });

  test('a missing echo filter always opens muted in Talk mode', () {
    when(() => native.echo('', any())).thenThrow(StateError('missing'));
    when(device.start).thenReturn(0);
    final opened =
        handler.handle(const Open(configuration), context) as SpeechOpened;
    expect(opened.handsFree, isFalse);
    verify(() => native.device('', any(), muted: true)).called(1);
    expect(handler.handle(const Close(), context), isA<SpeechClosed>());
  });

  test('a muted launch stays muted even when hands-free is qualified', () {
    const muted = SpeechConfiguration(
      sessionId: 1,
      generation: 1,
      muted: true,
      libraries: libraries,
      models: modelPaths,
    );
    when(device.start).thenReturn(0);
    final opened = handler.handle(const Open(muted), context) as SpeechOpened;
    expect(opened.handsFree, isTrue);
    verify(() => native.device('', any(), muted: true)).called(1);
    expect(handler.handle(const Close(), context), isA<SpeechClosed>());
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
      when(device.start).thenReturn(0);
      when(device.refresh).thenReturn(true);
      when(() => device.status).thenReturn(arena<bestie_ma_levels>().ref);
      when(() => device.read(any(), any(), 480)).thenReturn(true);
      fakeAsync((time) {
        expect(
          handler.handle(const Open(configuration), request),
          isA<SpeechOpened>(),
        );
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
        verifyNever(() => models.feed(any(), any()));
        verifyNever(models.next);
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
      final runtime = LocalSpeechRuntime(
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
      final unavailable = LocalSpeechRuntime(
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
    verifyNever(
      () => native.models(
        any(),
        any(),
        synthesisSeed: any(named: 'synthesisSeed'),
      ),
    );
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
        verifyNever(
          () => native.models(
            any(),
            any(),
            synthesisSeed: any(named: 'synthesisSeed'),
          ),
        );
      },
    );

    for (final fault in _Fault.values) {
      test('headless duplex with model pack, ${fault.name}', () {
        final playback = _Device();
        final converter = _Converter();
        final status = arena<bestie_ma_levels>().ref;
        var response = 0;
        var written = 0;
        var interrupted = false;
        var recognized = false;
        var transferred = false;
        var opened = false;
        when(() => native.device('', any(), muted: true)).thenAnswer((_) {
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
          out[0] = interrupted && fault == _Fault.lateOutput ? 0.1 : 0;
          status.position += 480;
          transferred = true;
          return fault != _Fault.transfer;
        });
        when(() => playback.read(any(), any(), 480)).thenAnswer((call) {
          if (!transferred) return false;
          transferred = false;
          final mic = call.positionalArguments.first as Pointer<Float>;
          final trigger = fault == _Fault.selfTrigger || written >= 152;
          if (response == 2 && trigger) {
            mic.asTypedList(480).fillRange(0, 480, 0.2);
          }
          return true;
        });
        when(() => models.pending).thenReturn(fault == _Fault.timeout ? 65 : 0);
        when(() => models.speak(any())).thenAnswer((_) {
          response++;
          written = 0;
          return true;
        });
        when(() => models.read(any())).thenAnswer((_) {
          if (response == 1 && written >= 20 && fault != _Fault.overflow) {
            return -1;
          }
          return 480;
        });
        when(() => models.rate).thenReturn(48000);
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
        when(() => models.feed(any(), 480)).thenReturn(true);
        when(models.next).thenAnswer((_) {
          if (!interrupted || recognized) return null;
          recognized = true;
          return Recognition(
            fault == _Fault.shortTranscript
                ? 'brown fox jumps over the lazy dog'
                : 'the quick brown fox jumps over the lazy dog',
            complete: true,
          );
        });
        fakeAsync((time) {
          Object? outcome;
          final operation = handler.handle(
            const Verify(libraries, modelPaths),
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
          if (fault == _Fault.none) {
            expect(outcome, isA<SpeechVerified>());
            expect(interrupted, isTrue);
          } else {
            const messages = {
              _Fault.transfer: 'Synthetic duplex transfer failed',
              _Fault.selfTrigger: 'self-interruption',
              _Fault.lateOutput: 'Late output',
              _Fault.shortTranscript: 'Unexpected round trip',
              _Fault.overflow: 'Recording buffer full',
              _Fault.timeout: 'timed out',
            };
            expect(
              outcome,
              isA<StateError>().having(
                (e) => e.message,
                'reason',
                contains(messages[fault]),
              ),
            );
          }
          verifyNever(playback.start);
        });
      });
    }
  });
}
