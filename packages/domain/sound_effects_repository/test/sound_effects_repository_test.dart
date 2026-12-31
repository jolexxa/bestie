import 'dart:async';

import 'package:audio_protocol/audio_protocol.dart' show AudioPreparationResult;
import 'package:cancellation/cancellation.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sound_effects_client/sound_effects_client.dart';
import 'package:sound_effects_repository/sound_effects_repository.dart';
import 'package:test/test.dart';

class _Client extends Mock implements SoundEffectsClient {}

class _Track extends Mock implements SoundPlayback {}

_Track _track([Completer<SoundCompletion>? done]) {
  final track = _Track();
  final completion = done ?? Completer<SoundCompletion>();
  when(() => track.done).thenAnswer((_) => completion.future);
  when(
    track.stop,
  ).thenAnswer((_) async => PlaybackControlResult.applied);
  return track;
}

Matcher _skipped(SoundIssue issue) =>
    isA<SoundSkipped>().having((result) => result.issue, 'issue', issue);

void main() {
  late _Client client;
  late StreamController<bool> changes;

  setUpAll(() => registerFallbackValue(CancellationToken.none));

  setUp(() {
    changes = StreamController<bool>.broadcast(sync: true);
    addTearDown(changes.close);
    client = _Client();
    when(
      client.preload,
    ).thenAnswer((_) async => AudioPreparationResult.ready);
  });

  SoundEffectsRepository create({bool enabled = true}) {
    final effects = SoundEffectsRepository(
      client,
      enabled: enabled,
      changes: changes.stream,
    );
    addTearDown(effects.dispose);
    return effects;
  }

  Future<PlayResult> request(
    SoundEffect sound, {
    bool loop = false,
    double volume = 1,
  }) => client.play(
    sound,
    loop: loop,
    volume: volume,
    cancellation: any(named: 'cancellation'),
  );

  test('a preference change before startup opens no audio', () async {
    final effects = create();
    changes.add(false);
    await effects.prepare();
    expect(
      await effects.playSound(callStartSound),
      _skipped(SoundIssue.disabled),
    );
    verifyZeroInteractions(client);
  });

  test('only enabling effects warms the assets for interactive use', () async {
    final effects = create(enabled: false);
    await effects.prepare();
    await effects.prepare();
    changes.add(false);
    verifyZeroInteractions(client);

    changes
      ..add(true)
      ..add(true);
    await effects.prepare();
    verify(client.preload).called(1);
    verifyNoMoreInteractions(client);
  });

  test('early playback joins warmup and waits only for acceptance', () async {
    final warm = Completer<AudioPreparationResult>();
    when(client.preload).thenAnswer((_) => warm.future);
    final loop = _track();
    when(
      () => request(callRingSound, loop: true, volume: .5),
    ).thenAnswer((_) async => SoundStarted(loop));
    final effects = create();
    final first = effects.prepare();
    final pending = effects.playSound(callRingSound, loop: true, volume: .5);
    expect(effects.prepare(), same(first));
    verify(client.preload).called(1);
    verifyNoMoreInteractions(client);

    warm.complete(AudioPreparationResult.incomplete);
    final result = await pending as SoundStarted;
    expect(result.playback, same(loop));
    verifyNever(loop.stop);
  });

  test('a failed preload still permits a later playback attempt', () async {
    when(
      client.preload,
    ).thenAnswer((_) async => AudioPreparationResult.unavailable);
    when(
      () => request(callReadySound),
    ).thenAnswer((_) async => const SoundSkipped(SoundIssue.missing));

    expect(
      await create().playSound(callReadySound),
      _skipped(SoundIssue.missing),
    );
  });

  test('disabling stops only live tracks, including repeated plays', () async {
    final finished = Completer<SoundCompletion>();
    final one = _track(finished);
    final two = _track();
    final three = _track();
    final tracks = [one, two, three].iterator;
    when(() => request(callStartSound)).thenAnswer((_) async {
      expect(tracks.moveNext(), isTrue);
      return SoundStarted(tracks.current);
    });
    final effects = create();
    for (final track in [one, two, three]) {
      final result = await effects.playSound(callStartSound) as SoundStarted;
      expect(result.playback, same(track));
    }
    finished.complete(SoundCompletion.finished);
    await finished.future;

    changes.add(false);
    expect(
      await effects.playSound(callEndSound),
      _skipped(SoundIssue.disabled),
    );
    await effects.dispose();
    verifyNever(one.stop);
    verify(two.stop).called(1);
    verify(three.stop).called(1);
  });

  test('the caller can withdraw a play during preparation', () async {
    final warm = Completer<AudioPreparationResult>();
    when(client.preload).thenAnswer((_) => warm.future);
    final source = CancellationTokenSource();
    final pending = create().playSound(
      callStartSound,
      cancellation: source.token,
    );
    source.cancel();
    warm.complete(AudioPreparationResult.ready);
    expect(await pending, _skipped(SoundIssue.cancelled));
    verify(client.preload).called(1);
    verifyNoMoreInteractions(client);
  });

  test(
    're-enabling cannot revive a pending track from an earlier play',
    () async {
      final waiting = Completer<CancellationToken>();
      final acknowledgement = Completer<PlayResult>();
      final stale = _track();
      final current = _track();
      when(() => request(callStartSound)).thenAnswer((invocation) {
        waiting.complete(
          invocation.namedArguments[#cancellation] as CancellationToken,
        );
        return acknowledgement.future;
      });
      when(
        () => request(callEndSound),
      ).thenAnswer((_) async => SoundStarted(current));
      final effects = create();
      final pending = effects.playSound(callStartSound);
      final token = await waiting.future;
      final cancelled = token.cancelled;
      changes
        ..add(false)
        ..add(true);
      expect(token.isCancellationRequested, isTrue);
      await cancelled;
      await effects.playSound(callEndSound);

      acknowledgement.complete(SoundStarted(stale));
      expect(await pending, _skipped(SoundIssue.cancelled));
      verify(stale.stop).called(1);
      verifyNever(current.stop);
    },
  );

  test('disposal joins startup and refuses all subsequent sounds', () async {
    final warm = Completer<AudioPreparationResult>();
    when(client.preload).thenAnswer((_) => warm.future);
    final effects = create();
    final pending = effects.playSound(callStartSound);
    final stopped = effects.dispose();
    expect(effects.dispose(), same(stopped));
    expect(changes.hasListener, isFalse);
    await effects.prepare();
    expect(
      await effects.playSound(callEndSound),
      _skipped(SoundIssue.unavailable),
    );
    warm.complete(AudioPreparationResult.ready);
    await stopped;

    expect(await pending, _skipped(SoundIssue.cancelled));
    verify(client.preload).called(1);
    verifyNoMoreInteractions(client);
  });

  test(
    'shutdown waits for a retiring loop without stopping it twice',
    () async {
      final track = _track();
      final stopped = Completer<PlaybackControlResult>();
      when(track.stop).thenAnswer((_) => stopped.future);
      when(
        () => request(callRingSound, loop: true),
      ).thenAnswer((_) async => SoundStarted(track));
      final effects = create();
      await effects.playSound(callRingSound, loop: true);

      changes.add(false);
      final order = <String>[];
      final shutdown = effects.dispose().then((_) => order.add('disposed'));
      await Future<void>.delayed(Duration.zero);
      order.add('loop released');
      stopped.complete(PlaybackControlResult.applied);
      await shutdown;

      expect(order, ['loop released', 'disposed']);
      verify(track.stop).called(1);
    },
  );

  test(
    'caller cancellation after acceptance leaves track ownership intact',
    () async {
      final track = _track();
      when(
        () => request(callReadySound),
      ).thenAnswer((_) async => SoundStarted(track));
      final effects = create();
      final source = CancellationTokenSource();
      final result = await effects.playSound(
        callReadySound,
        cancellation: source.token,
      );
      source.cancel();

      expect((result as SoundStarted).playback, same(track));
      verifyNever(track.stop);
      await effects.dispose();
      verify(track.stop).called(1);
    },
  );
}
