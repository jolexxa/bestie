import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:mocktail/mocktail.dart' hide Verify;
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/speech_runtime.dart';
import 'package:speech_runtime/src/audio_loop.dart';
import 'package:speech_runtime/src/requests.dart';
import 'package:speech_runtime/src/speech_worker.dart';
import 'package:test/test.dart';

import 'fixture.dart';

class _Worker extends Mock
    implements IsolateWorker<SpeechRequest<Object>, Object> {}

class _Loop extends Mock implements AudioLoop {}

class _Events extends Mock implements IsolateEventSink {}

void main() {
  const open = Open(configuration);
  const close = Close();
  const mute = Mute(muted: true, generation: 3);
  const speak = Speak(2, 'hello', voice: 'tilly');
  const interrupt = Interrupt(2);
  const context = IsolateRequestContext.none;

  setUpAll(() => registerFallbackValue(open));

  group('control channel', () {
    late _Worker worker;
    late LocalSpeechRuntime runtime;
    late StreamController<SpeechEvent> events;

    setUp(() {
      worker = _Worker();
      events = StreamController<SpeechEvent>.broadcast();
      when(() => worker.events).thenAnswer((_) => events.stream);
      when(worker.close).thenAnswer((_) async {});
      when(() => worker.send(any())).thenAnswer((call) async {
        final request =
            call.positionalArguments.single as SpeechRequest<Object>;
        final value = switch (request) {
          Open() => const SpeechOpened(),
          Close() => const SpeechClosed(),
          Mute() => const MuteApplied(),
          Speak() => const SpeechQueued(),
          Interrupt() => const PlaybackStopped(),
          Verify() => const SpeechVerified(),
        };
        return IsolateSucceeded(value);
      });
      runtime = LocalSpeechRuntime(
        spawn: () async => IsolateSpeechWorker(worker),
      );
    });
    tearDown(() async {
      await runtime.close();
      await events.close();
    });

    test(
      'forwards controls in order and keeps listening across calls',
      () async {
        const first = PlaybackStarted(1, 1);
        const second = PlaybackStarted(2, 2);
        final received = runtime.events.take(2).toList();
        expect(await runtime.open(configuration), isA<SpeechOpened>());
        expect(await runtime.open(configuration), isA<SpeechOpenFailed>());
        events.add(first);
        expect(
          await runtime.setMuted(muted: true, generation: 3),
          isA<MuteApplied>(),
        );
        expect(
          await runtime.speak(2, 'hello', voice: 'tilly'),
          isA<SpeechQueued>(),
        );
        expect(await runtime.interrupt(2), isA<PlaybackStopped>());
        expect(await runtime.close(), isA<SpeechClosed>());
        expect(events.hasListener, isFalse);
        expect(await runtime.open(configuration), isA<SpeechOpened>());
        events.add(second);
        expect(await received, [first, second]);
        final calls = verify(() => worker.send(captureAny())).captured;
        expect(calls, [
          isA<Open>(),
          isA<Mute>(),
          isA<Speak>(),
          isA<Interrupt>(),
          isA<Close>(),
          isA<Open>(),
        ]);
      },
    );

    test(
      'hangup waits for native acknowledgement before closing transport',
      () async {
        await runtime.open(configuration);
        final gate = Completer<IsolateResult<Object>>();
        when(() => worker.send(close)).thenAnswer((_) => gate.future);
        final stopped = runtime.close();
        await Future<void>.value();
        verifyNever(worker.close);
        gate.complete(const IsolateSucceeded(SpeechClosed()));
        expect(await stopped, isA<SpeechClosed>());
        verify(worker.close).called(1);
      },
    );

    test('closed or failed controls have operation-specific results', () async {
      expect(await runtime.close(), isA<SpeechClosed>());
      expect(
        await runtime.setMuted(muted: true, generation: 4),
        isA<MuteFailed>(),
      );
      expect(await runtime.speak(1, 'hi', voice: 'tilly'), isA<SpeakFailed>());
      expect(await runtime.interrupt(1), isA<InterruptFailed>());
      await runtime.open(configuration);
      when(
        () => worker.send(close),
      ).thenAnswer((_) async => const IsolateWorkerClosed());
      expect(await runtime.close(), isA<SpeechCloseFailed>());
      verify(worker.close).called(1);
    });

    test(
      'worker loss during idle reports the active session and allows retry',
      () async {
        await runtime.open(configuration);
        final lost = runtime.events.first;
        await events.close();
        final unavailable = await lost as SpeechUnavailable;
        expect(unavailable.sessionId, configuration.sessionId);
        expect(
          await runtime.speak(1, 'late', voice: 'tilly'),
          isA<SpeakFailed>(),
        );
        expect(await runtime.close(), isA<SpeechClosed>());
        verifyNever(() => worker.send(close));
        events = StreamController<SpeechEvent>.broadcast();
        expect(await runtime.open(configuration), isA<SpeechOpened>());
      },
    );

    test(
      'exit during startup overrides a late successful acknowledgement',
      () async {
        final pending = Completer<IsolateResult<Object>>();
        when(
          () => worker.send(any(that: isA<Open>())),
        ).thenAnswer((_) => pending.future);
        final starting = runtime.open(configuration);
        await pumpEventQueue();
        await events.close();
        pending.complete(const IsolateSucceeded(SpeechOpened()));
        expect(await starting, isA<SpeechOpenFailed>());
        verify(worker.close).called(1);
      },
    );

    test('normal shutdown does not signal unexpected loss', () async {
      final received = <SpeechEvent>[];
      final sub = runtime.events.listen(received.add);
      addTearDown(sub.cancel);
      await runtime.open(configuration);
      when(() => worker.send(close)).thenAnswer((_) async {
        await events.close();
        return const IsolateSucceeded(SpeechClosed());
      });
      await runtime.close();
      expect(received, isEmpty);
    });

    test('failed open detaches and permits a new session', () async {
      when(() => worker.send(any(that: isA<Open>()))).thenAnswer(
        (_) async => const IsolateSucceeded(SpeechOpenFailed('offline')),
      );
      expect(await runtime.open(configuration), isA<SpeechOpenFailed>());
      verify(worker.close).called(1);
      expect(events.hasListener, isFalse);
      when(
        () => worker.send(any(that: isA<Open>())),
      ).thenThrow(StateError('failed'));
      expect(await runtime.open(configuration), isA<SpeechOpenFailed>());
      verify(worker.close).called(1);
    });
  });

  group('worker resource lifetime', () {
    test('native resources survive turns but close exactly once', () {
      fakeAsync((time) {
        final loop = _Loop();
        when(loop.start).thenReturn(const SpeechOpened(handsFree: false));
        when(() => loop.mute(mute)).thenReturn(const MuteApplied());
        when(() => loop.speak(speak)).thenReturn(const SpeechQueued());
        when(() => loop.interrupt(2)).thenReturn(const PlaybackStopped());
        var freed = false;
        final handler = SpeechHandler(
          open: (_, arena, _) {
            arena.onReleaseAll(() => freed = true);
            return AudioPreparation.ready(loop);
          },
        );
        final opened = handler.handle(open, context) as SpeechOpened;
        expect(opened.handsFree, isFalse);
        time.elapse(const Duration(milliseconds: 15));
        verify(loop.tick).called(3);
        expect(handler.handle(mute, context), isA<MuteApplied>());
        expect(handler.handle(speak, context), isA<SpeechQueued>());
        expect(handler.handle(interrupt, context), isA<PlaybackStopped>());
        expect(freed, isFalse);
        expect(handler.handle(close, context), isA<SpeechClosed>());
        expect(freed, isTrue);
        expect(handler.handle(speak, context), isA<SpeakFailed>());
        expect(handler.handle(mute, context), isA<MuteFailed>());
        expect(handler.handle(interrupt, context), isA<InterruptFailed>());
        verify(loop.dispose).called(1);
        expect(time.periodicTimerCount, 0);
      });
    });

    test('a duplicate open never replaces the running device pump', () {
      fakeAsync((time) {
        final loop = _Loop();
        when(loop.start).thenReturn(const SpeechOpened());
        final handler = SpeechHandler(
          open: (_, _, _) => AudioPreparation.ready(loop),
        );
        expect(handler.handle(open, context), isA<SpeechOpened>());
        expect(handler.handle(open, context), isA<SpeechOpenFailed>());
        expect(time.periodicTimerCount, 1);
        expect(handler.handle(close, context), isA<SpeechClosed>());
        verify(loop.dispose).called(1);
      });
    });

    test('partial startup releases the arena without starting the timer', () {
      var released = false;
      final handler = SpeechHandler(
        open: (_, arena, _) {
          arena.onReleaseAll(() => released = true);
          throw StateError('device unavailable');
        },
      );
      expect(handler.handle(open, context), isA<SpeechOpenFailed>());
      expect(released, isTrue);
    });

    test('terminal audio failure stops pumping and reports its session', () {
      fakeAsync((time) {
        final loop = _Loop();
        final events = _Events();
        when(loop.start).thenReturn(const SpeechOpened());
        when(loop.tick).thenThrow(StateError('Audio device disconnected.'));
        final handler = SpeechHandler(
          open: (_, _, _) => AudioPreparation.ready(loop),
        );
        final request = IsolateRequestContext(
          cancellationToken: context.cancellationToken,
          events: events,
        );
        expect(handler.handle(open, request), isA<SpeechOpened>());
        time.elapse(const Duration(seconds: 1));
        verify(loop.dispose).called(1);
        verify(loop.tick).called(1);
        final failure =
            verify(() => events.emit(captureAny())).captured.single
                as SpeechUnavailable;
        expect(failure.sessionId, configuration.sessionId);
        expect(failure.reason, 'Audio device disconnected.');
        expect(time.periodicTimerCount, 0);
      });
    });
  });

  group('verification', () {
    test('a partial or empty pack fails before worker startup', () async {
      final runtime = LocalSpeechRuntime(
        spawn: () => fail('incomplete models cannot reach a worker'),
      );
      for (final models in const [
        SpeechModels(asr: '', tts: '', voice: ''),
        SpeechModels(asr: ' ', tts: 'tts', voice: 'tilly'),
        SpeechModels(asr: 'asr', tts: '', voice: 'tilly'),
        SpeechModels(asr: 'asr', tts: 'tts', voice: ''),
      ]) {
        expect(
          await runtime.verify(libraries, models),
          isA<SpeechVerificationFailed>().having(
            (e) => e.reason,
            'reason',
            contains('complete speech pack'),
          ),
        );
      }
    });

    test(
      'each verification closes its own worker and leaves live calls active',
      () async {
        final live = _Worker();
        final synthetic = _Worker();
        final roundTrip = _Worker();
        final workers = [live, synthetic, roundTrip];
        final runtime = LocalSpeechRuntime(
          spawn: () async => IsolateSpeechWorker(workers.removeAt(0)),
        );
        final liveEvents = StreamController<SpeechEvent>.broadcast();
        addTearDown(liveEvents.close);
        when(() => live.events).thenAnswer((_) => liveEvents.stream);
        when(live.close).thenAnswer((_) async {});
        when(() => live.send(any(that: isA<Open>()))).thenAnswer(
          (_) async => const IsolateSucceeded(SpeechOpened()),
        );
        when(() => live.send(close)).thenAnswer(
          (_) async => const IsolateSucceeded(SpeechClosed()),
        );
        when(synthetic.close).thenAnswer((_) async {});
        when(roundTrip.close).thenAnswer((_) async {});
        when(() => synthetic.send(any())).thenAnswer(
          (_) async => const IsolateSucceeded(SpeechVerified()),
        );
        const failed = SpeechVerificationFailed('invalid audio');
        when(() => roundTrip.send(any())).thenAnswer(
          (_) async => const IsolateSucceeded(failed),
        );
        expect(await runtime.open(configuration), isA<SpeechOpened>());
        expect(await runtime.verify(libraries, null), isA<SpeechVerified>());
        expect(await runtime.verify(libraries, modelPaths), same(failed));
        final basic =
            verify(() => synthetic.send(captureAny())).captured.single
                as Verify;
        expect(basic.libraries, same(libraries));
        expect(basic.models, isNull);
        final full =
            verify(() => roundTrip.send(captureAny())).captured.single
                as Verify;
        expect(full.libraries, same(libraries));
        expect(full.models, same(modelPaths));
        verify(synthetic.close).called(1);
        verify(roundTrip.close).called(1);
        verifyNever(live.close);
        expect(await runtime.close(), isA<SpeechClosed>());
        verify(live.close).called(1);
      },
    );

    test(
      'transport and cleanup exceptions are verification failures',
      () async {
        final worker = _Worker();
        final runtime = LocalSpeechRuntime(
          spawn: () async => IsolateSpeechWorker(worker),
        );
        when(worker.close).thenAnswer((_) async {});
        when(() => worker.send(any())).thenThrow(StateError('send failed'));
        expect(
          await runtime.verify(libraries, null),
          isA<SpeechVerificationFailed>().having(
            (e) => e.reason,
            'reason',
            contains('send failed'),
          ),
        );
        verify(worker.close).called(1);
        when(() => worker.send(any())).thenAnswer(
          (_) async => const IsolateSucceeded(SpeechVerified()),
        );
        when(worker.close).thenThrow(StateError('cleanup failed'));
        expect(
          await runtime.verify(libraries, null),
          isA<SpeechVerificationFailed>().having(
            (e) => e.reason,
            'reason',
            contains('cleanup failed'),
          ),
        );
      },
    );
  });
}
