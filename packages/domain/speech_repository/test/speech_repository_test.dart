import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:speech_client/speech_client.dart' show SpeechClient;
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';

class _Client extends Mock implements SpeechClient {}

void main() {
  late _Client client;
  late SpeechRepository repository;
  late SpeechSession session;
  late StreamController<SpeechEvent> input;
  late List<SpeechEvent> received;
  late StreamSubscription<SpeechEvent> subscription;
  void acquire() {
    session = (repository.acquire() as SpeechAcquired).session;
    subscription = session.events.listen(received.add);
  }

  const grub = SpeechOutput(voice: 'grub', speed: 1.5);
  const models = SpeechModels(
    asr: 'asr',
    tts: 'tts',
    voice: 'tilly',
  );

  setUp(() {
    client = _Client();
    input = StreamController<SpeechEvent>.broadcast(sync: true);
    received = [];
    when(() => client.events).thenAnswer((_) => input.stream);
    when(
      () => client.open(
        models,
        sessionId: any(named: 'sessionId'),
        generation: any(named: 'generation'),
        muted: any(named: 'muted'),
      ),
    ).thenAnswer((_) async => const SpeechOpened());
    when(
      () => client.setMuted(
        muted: any(named: 'muted'),
        generation: any(named: 'generation'),
      ),
    ).thenAnswer((_) async => const MuteApplied());
    when(
      () => client.speak(any(), any(), output: grub),
    ).thenAnswer((_) async => const SpeechQueued());
    when(client.close).thenAnswer((_) async => const SpeechClosed());
    repository = SpeechRepository(client);
    acquire();
  });
  tearDown(() async {
    await subscription.cancel();
    await repository.dispose();
    await input.close();
  });

  test('verification preserves the active capture session', () async {
    const passed = SpeechVerified();
    const failed = SpeechVerificationFailed('cannot load models');
    when(() => client.verify(null)).thenAnswer((_) async => passed);
    when(() => client.verify(models)).thenAnswer((_) async => failed);
    await session.open(models);
    expect(await repository.verify(null), same(passed));
    expect(await repository.verify(models), same(failed));
    const heard = SpeechFinal(1, 1, 1, 'still listening');
    input.add(heard);
    expect(received, [heard]);
    verifyNever(client.close);
  });

  test(
    'closed handles cannot command a replacement session',
    () async {
      expect(await session.setMuted(muted: false), isA<MuteFailed>());
      expect(await session.speak(1, 'hi', output: grub), isA<SpeakFailed>());
      expect(await session.open(models), isA<SpeechOpened>());
      expect(await session.open(models), isA<SpeechOpenFailed>());
      expect(repository.acquire(), isA<SpeechRefused>());
      final stale = session;
      final closing = session.close();
      expect(repository.acquire(), isA<SpeechRefused>());
      expect(session.close(), same(closing));
      expect(await closing, isA<SpeechClosed>());
      verify(client.close).called(1);
      expect(input.hasListener, isFalse);
      acquire();
      await session.open(models);
      expect(await stale.open(models), isA<SpeechOpenFailed>());
      expect(await stale.speak(1, 'stale', output: grub), isA<SpeakFailed>());
      expect(await stale.setMuted(muted: true), isA<MuteFailed>());
      expect(stale.close(), same(closing));
      await stale.interrupt(1);
      verifyNever(() => client.interrupt(any()));
      verifyNever(client.close);
      const fresh = SpeechFinal(2, 1, 1, 'new');
      input
        ..add(const SpeechFinal(1, 1, 2, 'old'))
        ..add(fresh);
      expect(received, [fresh]);
    },
  );

  test(
    'only non-empty finals and live partials pass, in utterance order',
    () async {
      await session.open(models);
      const onset = SpeechOnset(1, 1, 1);
      const confirmed = SpeechConfirmed(1, 1, 1);
      const partial = SpeechPartial(1, 1, 1, 'h');
      const first = SpeechFinal(1, 1, 1, 'hi');
      const last = SpeechFinal(1, 1, 3, 'again');
      input
        ..add(onset)
        ..add(confirmed)
        ..add(partial)
        ..add(first)
        ..add(confirmed)
        ..add(partial)
        ..add(first)
        ..add(const SpeechFinal(1, 1, 2, '  '))
        ..add(last)
        ..add(first);
      expect(received, [onset, confirmed, partial, first, last]);
    },
  );

  test(
    'a capture gap closes the old utterance without ending the session',
    () async {
      await session.open(models);
      const gap = CaptureInterrupted(1, 1, 2);
      const resumed = CaptureResumed(1, 1);
      const next = SpeechFinal(1, 1, 3, 'fresh');
      input
        ..add(gap)
        ..add(const SpeechPartial(1, 1, 2, 'old'))
        ..add(resumed)
        ..add(const SpeechConfirmed(1, 1, 2))
        ..add(const SpeechFinal(1, 1, 2, 'old'))
        ..add(next)
        ..add(gap)
        ..add(next);
      expect(received, [gap, resumed, next]);
      expect(session.state, SpeechSessionState.listening);
    },
  );

  test('invalidates immediately and serializes rapid mute changes', () async {
    final gate = Completer<MuteResult>();
    when(
      () => client.setMuted(muted: true, generation: 2),
    ).thenAnswer((_) => gate.future);
    await session.open(models);
    final muted = session.setMuted(muted: true);
    input.add(const SpeechFinal(1, 1, 1, 'late'));
    final listening = session.setMuted(muted: false);
    await Future<void>.value();
    verifyNever(() => client.setMuted(muted: false, generation: 3));
    input.add(const SpeechFinal(1, 3, 1, 'too early'));
    gate.complete(const MuteApplied());
    await muted;
    await listening;
    const current = MicLevel(1, 3, 0.5);
    input
      ..add(const MicLevel(1, 2, 0.4))
      ..add(current);
    expect(received, [current]);
  });

  test(
    'capture stays gated after failed unmute or loss of alignment',
    () async {
      when(
        () => client.setMuted(muted: false, generation: 2),
      ).thenAnswer((_) async => const MuteFailed('no mic'));
      await session.open(models, muted: true);
      input.add(const SpeechFinal(1, 1, 1, 'muted'));
      expect(await session.setMuted(muted: false), isA<MuteFailed>());
      input.add(const SpeechFinal(1, 2, 1, 'failed'));
      await session.setMuted(muted: false);
      const unavailable = SpeechUnavailable(1, 'disconnected');
      input
        ..add(unavailable)
        ..add(const SpeechFinal(1, 3, 1, 'lost'));
      expect(received, [unavailable]);
    },
  );

  test(
    'missing echo cancellation requires an explicit listen request',
    () async {
      when(
        () => client.open(models, sessionId: 1, generation: 1, muted: false),
      ).thenAnswer((_) async => const SpeechOpened(handsFree: false));
      await session.open(models);
      input.add(const SpeechFinal(1, 1, 1, 'echo'));
      await session.setMuted(muted: false);
      const requested = SpeechFinal(1, 2, 1, 'requested');
      input.add(requested);
      expect(received, [requested]);
    },
  );

  test(
    'playback can progress while muted, keeping only the latest reply',
    () async {
      await session.open(models, muted: true);
      await session.speak(1, 'first', output: grub);
      await session.speak(2, 'second', output: grub);
      const started = PlaybackStarted(1, 2);
      const finished = PlaybackFinished(1, 2);
      input
        ..add(const PlaybackStarted(1, 1))
        ..add(started)
        ..add(finished)
        ..add(finished);
      expect(received, [started, finished]);
    },
  );

  test(
    'only a matching interrupt cancels playback, even on a late finish',
    () async {
      when(
        () => client.interrupt(3),
      ).thenAnswer((_) async => const PlaybackStopped());
      await session.open(models);
      await session.speak(3, 'hi', output: grub);
      await session.interrupt(2);
      await session.interrupt(3);
      await session.interrupt(3);
      input.add(const PlaybackFinished(1, 3));
      verifyNever(() => client.interrupt(2));
      verify(() => client.interrupt(3)).called(1);
      expect(received, isEmpty);
    },
  );

  test('a failed synthesis leaves no current reply', () async {
    when(
      () => client.speak(1, 'hi', output: grub),
    ).thenAnswer((_) async => const SpeakFailed('failed'));
    await session.open(models);
    expect(await session.speak(1, 'hi', output: grub), isA<SpeakFailed>());
    input.add(const PlaybackStarted(1, 1));
    expect(received, isEmpty);
  });

  test(
    'late playback failure cannot clear a retry with the same reply id',
    () async {
      final pending = Completer<SpeakResult>();
      when(
        () => client.speak(1, 'old', output: grub),
      ).thenAnswer((_) => pending.future);
      await session.open(models);
      final old = session.speak(1, 'old', output: grub);
      await session.close();
      acquire();
      await session.open(models);
      await session.speak(1, 'new', output: grub);
      pending.complete(const SpeakFailed('lost device'));
      expect(await old, isA<SpeakFailed>());
      const fresh = PlaybackStarted(2, 1);
      input
        ..add(const PlaybackFinished(1, 1))
        ..add(fresh);
      expect(received, [fresh]);
    },
  );

  test(
    'an opening error still closes the client and permits recovery',
    () async {
      final pending = Completer<SpeechOpenResult>();
      when(
        () => client.open(models, sessionId: 1, generation: 1, muted: false),
      ).thenAnswer((_) => pending.future);
      final opening = session.open(models);
      final closing = session.close();
      pending.completeError(StateError('transport closed'));
      expect((await opening as SpeechOpenFailed).reason, contains('transport'));
      expect(await closing, isA<SpeechClosed>());
      verify(client.close).called(1);
      acquire();
      expect(await session.open(models), isA<SpeechOpened>());
    },
  );

  test('hangup revokes capture immediately while opening drains', () async {
    final gate = Completer<SpeechOpenResult>();
    when(
      () => client.open(models, sessionId: 1, generation: 1, muted: false),
    ).thenAnswer((_) => gate.future);
    final opening = session.open(models);
    final mute = session.setMuted(muted: true);
    final closing = session.close();
    verify(client.close).called(1);
    expect(await mute, isA<MuteFailed>());
    expect(repository.acquire(), isA<SpeechRefused>());
    gate.complete(const SpeechOpened());
    expect(await opening, isA<SpeechOpenFailed>());
    expect(await closing, isA<SpeechClosed>());
    verifyNever(client.close);
  });

  test('microphone transitions and shutdown are observable in order', () async {
    expect(session.state, SpeechSessionState.reserved);
    final phases = session.stream.toList();
    final started = session.open(models);
    expect(session.state, SpeechSessionState.opening);
    await started;
    await session.setMuted(muted: true);
    await session.setMuted(muted: false);
    input.add(const SpeechUnavailable(1, 'unplugged'));
    expect(session.state, SpeechSessionState.unavailable);
    expect(await session.setMuted(muted: false), isA<MuteFailed>());
    await repository.dispose();
    expect(session.state, SpeechSessionState.closed);
    expect(repository.acquire(), isA<SpeechRefused>());
    expect(await phases, [
      SpeechSessionState.opening,
      SpeechSessionState.listening,
      SpeechSessionState.changingMicrophone,
      SpeechSessionState.muted,
      SpeechSessionState.changingMicrophone,
      SpeechSessionState.listening,
      SpeechSessionState.unavailable,
      SpeechSessionState.closing,
      SpeechSessionState.closed,
    ]);
  });

  test('an unused reservation never touches the device', () async {
    final events = session.events.toList();
    await session.close();
    expect(await events, isEmpty);
    expect(input.hasListener, isFalse);
    verifyNever(client.close);
    acquire();
    expect(await session.open(models), isA<SpeechOpened>());
  });

  test('refused startup keeps ownership until cleanup completes', () async {
    when(
      () => client.open(models, sessionId: 1, generation: 1, muted: false),
    ).thenAnswer((_) async => const SpeechOpenFailed('offline'));
    expect(await session.open(models), isA<SpeechOpenFailed>());
    expect(session.state, SpeechSessionState.unavailable);
    expect(repository.acquire(), isA<SpeechRefused>());
    when(client.close).thenThrow(StateError('disconnected'));
    expect(await session.close(), isA<SpeechCloseFailed>());
    expect(session.state, SpeechSessionState.closed);
    acquire();
  });

  test(
    'loss during startup drains the worker before releasing ownership',
    () async {
      final gate = Completer<SpeechOpenResult>();
      when(
        () => client.open(models, sessionId: 1, generation: 1, muted: false),
      ).thenAnswer((_) => gate.future);
      final opening = session.open(models);
      input.add(const SpeechUnavailable(1, 'gone'));
      final closing = session.close();
      verify(client.close).called(1);
      await Future<void>.delayed(Duration.zero);
      expect(repository.acquire(), isA<SpeechRefused>());
      gate.complete(const SpeechOpened());
      expect(await opening, isA<SpeechOpenFailed>());
      await closing;
      verifyNever(client.close);
    },
  );

  test('close discards a queued microphone change', () async {
    await session.open(models);
    final changing = session.setMuted(muted: true);
    await session.close();
    expect(await changing, isA<MuteFailed>());
    verifyNever(() => client.setMuted(muted: true, generation: 2));
  });

  test('hangup revokes capture before an in-flight unmute returns', () async {
    final gate = Completer<MuteResult>();
    when(
      () => client.setMuted(muted: false, generation: 2),
    ).thenAnswer((_) => gate.future);
    await session.open(models, muted: true);
    final unmute = session.setMuted(muted: false);
    await pumpEventQueue();
    final closing = session.close();
    verify(client.close).called(1);
    expect(session.state, SpeechSessionState.closing);
    expect(repository.acquire(), isA<SpeechRefused>());
    gate.complete(const MuteApplied());
    await unmute;
    expect(await closing, isA<SpeechClosed>());
    expect(session.state, SpeechSessionState.closed);
    verifyNever(client.close);
  });

  test('a listener cancellation failure still shuts down the device', () async {
    await session.close();
    final broken = StreamController<SpeechEvent>(
      onCancel: () => throw StateError('listener'),
    );
    addTearDown(broken.close);
    when(() => client.events).thenAnswer((_) => broken.stream);
    acquire();
    await session.open(models);
    final result = await session.close();
    expect((result as SpeechCloseFailed).reason, contains('listener'));
    verify(client.close).called(1);
  });
}
