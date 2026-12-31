import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:speech_client/speech_client.dart' show SpeechClient;
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';

class _Client extends Mock implements SpeechClient {}

void main() {
  late _Client client;
  late SpeechRepository repository;
  late StreamController<SpeechEvent> input;
  late List<SpeechEvent> received;
  late StreamSubscription<SpeechEvent> subscription;
  const models = SpeechModels(
    asr: 'asr',
    tts: 'tts',
    codec: 'codec',
    tokenizer: 'tokens',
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
      () => client.speak(any(), any()),
    ).thenAnswer((_) async => const SpeechQueued());
    when(client.close).thenAnswer((_) async => const SpeechClosed());
    repository = SpeechRepository(client);
    subscription = repository.events.listen(received.add);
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
    await repository.open(models);
    expect(await repository.verify(null), same(passed));
    expect(await repository.verify(models), same(failed));
    const heard = SpeechFinal(1, 1, 1, 'still listening');
    input.add(heard);
    expect(received, [heard]);
    verifyNever(client.close);
  });

  test(
    'one owner, session invalidation, and listeners survive reopening',
    () async {
      expect(await repository.setMuted(muted: false), isA<MuteFailed>());
      expect(await repository.speak(1, 'hi'), isA<SpeakFailed>());
      expect(await repository.open(models), isA<SpeechOpened>());
      expect(await repository.open(models), isA<SpeechOpenFailed>());
      final closing = repository.close();
      expect(repository.close(), same(closing));
      expect(await closing, isA<SpeechClosed>());
      verify(client.close).called(1);
      expect(input.hasListener, isFalse);
      await repository.open(models);
      const fresh = SpeechFinal(3, 3, 1, 'new');
      input
        ..add(const SpeechFinal(1, 3, 2, 'old'))
        ..add(fresh);
      expect(received, [fresh]);
    },
  );

  test(
    'only non-empty finals and live partials pass, in utterance order',
    () async {
      await repository.open(models);
      const onset = SpeechOnset(1, 1, 1);
      const partial = SpeechPartial(1, 1, 1, 'h');
      const first = SpeechFinal(1, 1, 1, 'hi');
      const last = SpeechFinal(1, 1, 3, 'again');
      input
        ..add(onset)
        ..add(partial)
        ..add(first)
        ..add(partial)
        ..add(first)
        ..add(const SpeechFinal(1, 1, 2, '  '))
        ..add(last)
        ..add(first);
      expect(received, [onset, partial, first, last]);
    },
  );

  test('invalidates immediately and serializes rapid mute changes', () async {
    final gate = Completer<MuteResult>();
    when(
      () => client.setMuted(muted: true, generation: 2),
    ).thenAnswer((_) => gate.future);
    await repository.open(models);
    final muted = repository.setMuted(muted: true);
    input.add(const SpeechFinal(1, 1, 1, 'late'));
    final listening = repository.setMuted(muted: false);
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
      await repository.open(models, muted: true);
      input.add(const SpeechFinal(1, 1, 1, 'muted'));
      expect(await repository.setMuted(muted: false), isA<MuteFailed>());
      input.add(const SpeechFinal(1, 2, 1, 'failed'));
      await repository.setMuted(muted: false);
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
      await repository.open(models);
      input.add(const SpeechFinal(1, 1, 1, 'echo'));
      await repository.setMuted(muted: false);
      const requested = SpeechFinal(1, 2, 1, 'requested');
      input.add(requested);
      expect(received, [requested]);
    },
  );

  test(
    'playback can progress while muted, keeping only the latest reply',
    () async {
      await repository.open(models, muted: true);
      await repository.speak(1, 'first');
      await repository.speak(2, 'second');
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
      await repository.open(models);
      await repository.speak(3, 'hi');
      await repository.interrupt(2);
      await repository.interrupt(3);
      await repository.interrupt(3);
      input.add(const PlaybackFinished(1, 3));
      verifyNever(() => client.interrupt(2));
      verify(() => client.interrupt(3)).called(1);
      expect(received, isEmpty);
    },
  );

  test('a failed synthesis leaves no current reply', () async {
    when(
      () => client.speak(1, 'hi'),
    ).thenAnswer((_) async => const SpeakFailed('failed'));
    await repository.open(models);
    expect(await repository.speak(1, 'hi'), isA<SpeakFailed>());
    input.add(const PlaybackStarted(1, 1));
    expect(received, isEmpty);
  });

  test(
    'late playback failure cannot clear a retry with the same reply id',
    () async {
      final pending = Completer<SpeakResult>();
      when(() => client.speak(1, 'old')).thenAnswer((_) => pending.future);
      await repository.open(models);
      final old = repository.speak(1, 'old');
      await repository.close();
      await repository.open(models);
      await repository.speak(1, 'new');
      pending.complete(const SpeakFailed('lost device'));
      expect(await old, isA<SpeakFailed>());
      const fresh = PlaybackStarted(3, 1);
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
      final opening = expectLater(repository.open(models), throwsStateError);
      final closing = repository.close();
      pending.completeError(StateError('transport closed'));
      await opening;
      expect(await closing, isA<SpeechCloseFailed>());
      verify(client.close).called(1);
      expect(await repository.open(models), isA<SpeechOpened>());
    },
  );

  test('hangup waits for pending open and rejects queued controls', () async {
    final gate = Completer<SpeechOpenResult>();
    when(
      () => client.open(models, sessionId: 1, generation: 1, muted: false),
    ).thenAnswer((_) => gate.future);
    final opening = repository.open(models);
    final mute = repository.setMuted(muted: true);
    final closing = repository.close();
    expect(await mute, isA<MuteFailed>());
    verifyNever(client.close);
    gate.complete(const SpeechOpened());
    expect(await opening, isA<SpeechOpenFailed>());
    expect(await closing, isA<SpeechClosed>());
    verify(client.close).called(1);
  });
}
