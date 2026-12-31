import 'dart:async';

import 'package:audio_protocol/audio_protocol.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:mocktail/mocktail.dart' hide Verify;
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/speech_runtime.dart';
import 'package:speech_runtime/src/requests.dart';
import 'package:speech_runtime/src/speech_worker.dart';
import 'package:test/test.dart';

import 'fixture.dart';

class _Worker extends Mock
    implements IsolateWorker<SpeechRequest<Object>, Object> {}

class _Port extends Mock implements DuplexPort {}

class _Lease extends Mock implements DuplexLease {}

void main() {
  const close = Close();
  const endpoint = DuplexOpened(91, adapterPath: 'shared');
  late _Port port;
  late _Lease lease;

  setUpAll(() => registerFallbackValue(const Prepare(configuration)));

  setUp(() {
    port = _Port();
    when(() => port.adapterPath).thenReturn('offline');
    lease = _Lease();
    when(port.reserve).thenReturn(lease);
    when(lease.check).thenAnswer((_) async => AudioCheck.available);
    when(() => lease.open(handsFree: true)).thenAnswer((_) async => endpoint);
    when(lease.close).thenAnswer((_) async {});
  });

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
          Prepare() => const Prepared(handsFree: true),
          Attach() => const SpeechOpened(),
          Close() => const SpeechClosed(),
          Mute() => const MuteApplied(),
          Speak() => const SpeechQueued(),
          Interrupt() => const PlaybackStopped(),
          Verify() => const SpeechVerified(),
        };
        return IsolateSucceeded(value);
      });
      runtime = LocalSpeechRuntime(
        audio: port,
        spawn: () async => IsolateSpeechWorker(worker),
      );
    });
    tearDown(() async {
      await runtime.close();
      await events.close();
    });

    test('a rejected reservation is reported before preflight', () async {
      when(port.reserve).thenThrow(StateError('no audio runtime'));
      expect(await runtime.open(configuration), isA<SpeechOpenFailed>());
      verifyNever(lease.check);
      verifyNever(() => worker.send(any()));
    });

    test('an explicitly blocked microphone never loads models', () async {
      when(lease.check).thenAnswer((_) async => AudioCheck.blocked);
      final result = await runtime.open(configuration) as SpeechOpenFailed;
      expect(result, isA<MicrophoneBlocked>());
      expect(result.reason, contains('terminal or editor'));
      verifyNever(() => worker.send(any()));
      verifyNever(() => lease.open(handsFree: true));
      verify(lease.close).called(1);
    });

    test('unavailable audio does not imply a blocked microphone', () async {
      when(lease.check).thenAnswer((_) async => AudioCheck.unavailable);
      final result = await runtime.open(configuration) as SpeechOpenFailed;
      expect(result, isNot(isA<MicrophoneBlocked>()));
      expect(result.reason, contains('devices'));
      verifyNever(() => worker.send(any()));
      verify(lease.close).called(1);
    });

    test('a failed model load never opens the microphone', () async {
      when(() => worker.send(any(that: isA<Prepare>()))).thenAnswer(
        (_) async => const IsolateWorkerClosed(),
      );
      final result = await runtime.open(configuration);
      expect(result, isA<SpeechOpenFailed>());
      verifyNever(() => lease.open(handsFree: true));
      verify(lease.close).called(1);
      verify(worker.close).called(1);
    });

    test('permission withdrawal after preparation releases models', () async {
      when(() => lease.open(handsFree: true)).thenAnswer(
        (_) async => const DuplexFailed(AudioCheck.blocked),
      );
      expect(await runtime.open(configuration), isA<MicrophoneBlocked>());
      verifyInOrder([
        lease.check,
        () => worker.send(any(that: isA<Prepare>())),
        () => lease.open(handsFree: true),
        lease.close,
        () => worker.send(close),
        worker.close,
      ]);
      verifyNever(() => worker.send(any(that: isA<Attach>())));
    });

    test('without a filter the lease requires playback exclusion', () async {
      when(() => worker.send(any(that: isA<Prepare>()))).thenAnswer(
        (_) async => const IsolateSucceeded(Prepared(handsFree: false)),
      );
      when(() => lease.open(handsFree: false)).thenAnswer(
        (_) async => endpoint,
      );
      expect(await runtime.open(configuration), isA<SpeechOpened>());
      verify(() => lease.open(handsFree: false)).called(1);
      verifyNever(() => lease.open(handsFree: true));
    });

    test('close revokes permission while preflight is pending', () async {
      final check = Completer<AudioCheck>();
      when(lease.check).thenAnswer((_) => check.future);
      final start = runtime.open(configuration);
      final stopped = runtime.close();
      verify(lease.close).called(1);
      check.complete(AudioCheck.available);
      expect(await start, isA<SpeechOpenFailed>());
      expect(await stopped, isA<SpeechClosed>());
      verifyNever(() => worker.send(any()));
      verifyNever(() => lease.open(handsFree: true));
    });

    test('close reaps a worker that finishes spawning late', () async {
      final spawn = Completer<SpeechWorker>();
      runtime = LocalSpeechRuntime(audio: port, spawn: () => spawn.future);
      final start = runtime.open(configuration);
      await pumpEventQueue();
      final stopped = runtime.close();
      verify(lease.close).called(1);
      spawn.complete(IsolateSpeechWorker(worker));
      expect(await start, isA<SpeechOpenFailed>());
      expect(await stopped, isA<SpeechClosed>());
      verifyNever(() => worker.send(any(that: isA<Prepare>())));
      verifyNever(() => lease.open(handsFree: true));
      verify(worker.close).called(1);
    });

    test('hangup during model loading cannot open the microphone', () async {
      final loading = Completer<IsolateResult<Object>>();
      when(() => worker.send(any(that: isA<Prepare>()))).thenAnswer(
        (_) => loading.future,
      );
      final start = runtime.open(configuration);
      await pumpEventQueue();
      final stop = runtime.close();
      final duplicate = runtime.close();
      verify(lease.close).called(1);
      verifyNever(worker.close);
      expect(await runtime.open(configuration), isA<SpeechOpenFailed>());
      loading.complete(const IsolateSucceeded(Prepared(handsFree: true)));
      expect(await start, isA<SpeechOpenFailed>());
      expect(await stop, isA<SpeechClosed>());
      expect(await duplicate, isA<SpeechClosed>());
      verifyNever(() => lease.open(handsFree: true));
      verifyNever(() => worker.send(any(that: isA<Attach>())));
      verify(() => worker.send(close)).called(1);
      verify(worker.close).called(1);
    });

    test('a revoked hardware route is never handed to a worker', () async {
      final route = Completer<DuplexOpenResult>();
      when(() => lease.open(handsFree: true)).thenAnswer((_) => route.future);
      final start = runtime.open(configuration);
      await pumpEventQueue();
      final stop = runtime.close();
      verify(lease.close).called(1);
      route.complete(endpoint);
      expect(await start, isA<SpeechOpenFailed>());
      expect(await stop, isA<SpeechClosed>());
      verifyNever(() => worker.send(any(that: isA<Attach>())));
      verify(worker.close).called(1);
    });

    test('a late attach cannot resurrect a closed call', () async {
      final attaching = Completer<IsolateResult<Object>>();
      when(() => worker.send(any(that: isA<Attach>()))).thenAnswer(
        (_) => attaching.future,
      );
      final start = runtime.open(configuration);
      await pumpEventQueue();
      final stop = runtime.close();
      verify(lease.close).called(1);
      attaching.complete(const IsolateSucceeded(SpeechOpened()));
      expect(await start, isA<SpeechOpenFailed>());
      expect(await stop, isA<SpeechClosed>());
      verify(worker.close).called(1);
    });

    test('a hardware release error cannot leak the speech worker', () async {
      await runtime.open(configuration);
      when(lease.close).thenThrow(StateError('release failed'));
      final result = await runtime.close() as SpeechCloseFailed;
      expect(result.reason, contains('release failed'));
      verify(() => worker.send(close)).called(1);
      verify(worker.close).called(1);
    });

    test('transport errors become operation-specific failures', () async {
      await runtime.open(configuration);
      when(() => worker.send(any(that: isA<Speak>()))).thenThrow(
        StateError('speech failed'),
      );
      expect(
        await runtime.speak(3, 'hello', voice: 'tilly'),
        isA<SpeakFailed>(),
      );
      expect(await runtime.interrupt(3), isA<PlaybackStopped>());
    });

    test('losing the endpoint revokes capture and drops late events', () async {
      await runtime.open(configuration);
      final received = <SpeechEvent>[];
      final sub = runtime.events.listen(received.add);
      addTearDown(sub.cancel);
      const lost = SpeechUnavailable(7, 'disconnected');
      events
        ..add(lost)
        ..add(const SpeechFinal(7, 1, 1, 'late'));
      await pumpEventQueue();
      expect(received, [lost]);
      verify(lease.close).called(1);
      expect(await runtime.close(), isA<SpeechClosed>());
      verifyNever(lease.close);
      verify(worker.close).called(1);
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
          isA<Prepare>(),
          isA<Attach>().having(
            (r) => r.endpoint.token,
            'token',
            endpoint.token,
          ),
          isA<Mute>(),
          isA<Speak>(),
          isA<Interrupt>(),
          isA<Close>(),
          isA<Prepare>(),
          isA<Attach>().having(
            (r) => r.endpoint.token,
            'token',
            endpoint.token,
          ),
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
          () => worker.send(any(that: isA<Attach>())),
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
      when(() => worker.send(any(that: isA<Attach>()))).thenAnswer(
        (_) async => const IsolateSucceeded(SpeechOpenFailed('offline')),
      );
      expect(await runtime.open(configuration), isA<SpeechOpenFailed>());
      verify(worker.close).called(1);
      expect(events.hasListener, isFalse);
      when(
        () => worker.send(any(that: isA<Attach>())),
      ).thenThrow(StateError('failed'));
      expect(await runtime.open(configuration), isA<SpeechOpenFailed>());
      verify(worker.close).called(1);
    });
  });

  group('verification', () {
    test('a partial or empty pack fails before worker startup', () async {
      final runtime = LocalSpeechRuntime.offline(
        adapterPath: 'offline',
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
          audio: port,
          spawn: () async => IsolateSpeechWorker(workers.removeAt(0)),
        );
        final liveEvents = StreamController<SpeechEvent>.broadcast();
        addTearDown(liveEvents.close);
        when(() => live.events).thenAnswer((_) => liveEvents.stream);
        when(live.close).thenAnswer((_) async {});
        when(() => live.send(any(that: isA<Prepare>()))).thenAnswer(
          (_) async => const IsolateSucceeded(Prepared(handsFree: true)),
        );
        when(() => live.send(any(that: isA<Attach>()))).thenAnswer(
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
        expect(basic.adapterPath, 'offline');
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
        verify(port.reserve).called(1);
        verifyNever(lease.close);
        expect(await runtime.close(), isA<SpeechClosed>());
        verify(live.close).called(1);
      },
    );

    test(
      'transport and cleanup exceptions are verification failures',
      () async {
        final worker = _Worker();
        final runtime = LocalSpeechRuntime.offline(
          adapterPath: 'offline',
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
