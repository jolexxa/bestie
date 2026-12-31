import 'dart:async';

import 'package:audio_protocol/audio_protocol.dart';
import 'package:audio_runtime/audio_runtime.dart';
import 'package:audio_runtime/src/commands.dart';
import 'package:cancellation/cancellation.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

typedef _Command = AudioCommand<Object>;
typedef _Spawned = IsolateSpawnResult<_Command, Object>;
typedef _Response = IsolateResult<Object>;

class _Worker extends Mock implements IsolateWorker<_Command, Object> {}

void main() {
  const length = Duration(seconds: 2);
  const endpoint = DuplexOpened(27, adapterPath: 'mixer');
  const ready = IsolateSucceeded(AudioPreparationResult.ready);
  const began = IsolateSucceeded(Accepted(3, length));
  const applied = IsolateSucceeded(PlaybackControlResult.applied);

  late _Worker worker;
  late StreamController<AudioEvent> events;
  late LocalAudioRuntime runtime;
  late int starts;

  setUpAll(() => registerFallbackValue(const Check()));

  LocalAudioRuntime create(Future<_Spawned> Function() start) =>
      LocalAudioRuntime(
        'mixer',
        spawn: ({required commandHandler, debugName}) {
          expect(debugName, 'local-audio');
          starts++;
          return start();
        },
      );

  setUp(() {
    worker = _Worker();
    starts = 0;
    events = StreamController<AudioEvent>.broadcast();
    when(() => worker.events).thenAnswer((_) => events.stream);
    when(worker.close).thenAnswer((_) async {});
    when(() => worker.send(any())).thenAnswer((call) async {
      final request = call.positionalArguments.single as _Command;
      return switch (request) {
        Initialize() || Preload() => ready,
        PrepareOutput() => const IsolateSucceeded(OutputReady()),
        Play() => began,
        Control() => applied,
        Check() => const IsolateSucceeded(AudioCheck.available),
        Connect() => const IsolateSucceeded(endpoint),
        Disconnect() || Shutdown() => const IsolateSucceeded(true),
      };
    });
    runtime = create(() async => IsolateSpawnSucceeded(worker));
  });

  tearDown(() async {
    await runtime.dispose();
    await events.close();
  });

  Future<SoundPlayback> play() async =>
      (await runtime.play('tone') as SoundStarted).playback;

  Matcher skipped(SoundIssue issue) =>
      isA<SoundSkipped>().having((result) => result.issue, 'reason', issue);

  group('worker lifetime', () {
    test('the same startup serves output, preload and preflight', () async {
      final lease = runtime.reserve();
      expect(starts, 0);
      final boot = runtime.prepare();
      final paths = ['one', 'two'];
      final clips = runtime.preload(paths);
      paths.clear();
      final permission = lease.check();
      await boot;
      expect(await clips, AudioPreparationResult.ready);
      expect(await permission, AudioCheck.available);
      expect(starts, 1);
      final messages = verify(() => worker.send(captureAny())).captured;
      expect(messages, hasLength(3));
      expect((messages.first as Initialize).library, 'mixer');
      expect(messages.whereType<Preload>().single.paths, ['one', 'two']);
      expect(messages.whereType<Check>(), hasLength(1));
      await lease.close();
      verifyNever(() => worker.send(any(that: isA<Connect>())));
    });

    test('no device or worker is started by a cold shutdown', () async {
      await runtime.dispose();
      expect(await runtime.preload([]), AudioPreparationResult.unavailable);
      expect(await runtime.play('late'), skipped(SoundIssue.unavailable));
      expect(starts, 0);
      verifyZeroInteractions(worker);
    });

    test('a failed spawn is recoverable on a later request', () async {
      runtime = create(() async {
        if (starts == 1) throw StateError('No isolate');
        if (starts == 2) {
          return const IsolateSpawnFailed(message: 'busy', stackTrace: '');
        }
        return IsolateSpawnSucceeded(worker);
      });
      expect(await runtime.play('a'), skipped(SoundIssue.unavailable));
      expect(await runtime.preload([]), AudioPreparationResult.unavailable);
      expect(await runtime.preload([]), AudioPreparationResult.ready);
      expect(starts, 3);
    });

    test('a failed engine is closed before a retry', () async {
      when(() => worker.send(any(that: isA<Initialize>()))).thenAnswer(
        (_) async => const IsolateSucceeded(AudioPreparationResult.unavailable),
      );
      expect(await runtime.play('a'), skipped(SoundIssue.unavailable));
      verify(worker.close).called(1);
      expect(events.hasListener, isFalse);
      when(() => worker.send(any(that: isA<Initialize>()))).thenAnswer(
        (_) async => ready,
      );
      await runtime.prepare();
      expect(starts, 2);
    });

    test('late spawn is closed without loading the adapter', () async {
      final gate = Completer<_Spawned>();
      runtime = create(() => gate.future);
      final pending = runtime.play('a');
      final first = runtime.dispose();
      expect(runtime.dispose(), same(first));
      gate.complete(IsolateSpawnSucceeded(worker));
      expect(await pending, skipped(SoundIssue.unavailable));
      await first;
      verifyNever(() => worker.send(any(that: isA<Initialize>())));
      verify(worker.close).called(1);
    });

    test(
      'disposal during initialization cannot resurrect the worker',
      () async {
        final gate = Completer<_Response>();
        when(() => worker.send(any(that: isA<Initialize>()))).thenAnswer(
          (_) => gate.future,
        );
        final pending = runtime.prepare();
        await pumpEventQueue();
        final close = runtime.dispose();
        gate.complete(ready);
        await Future.wait([pending, close]);
        verify(worker.close).called(1);
        expect(await runtime.play('later'), skipped(SoundIssue.unavailable));
      },
    );

    test('disposal retires every handle before worker shutdown', () async {
      final first = await play();
      when(() => worker.send(any(that: isA<Play>()))).thenAnswer(
        (_) async => const IsolateSucceeded(Accepted(4, length)),
      );
      final second = await play();
      await runtime.dispose();
      expect(await first.done, SoundCompletion.stopped);
      expect(await second.done, SoundCompletion.stopped);
      expect(await second.stop(), PlaybackControlResult.ended);
      verifyInOrder([
        () => worker.send(any(that: isA<Shutdown>())),
        worker.close,
      ]);
    });

    test(
      'worker exit settles tracks and stale ids cannot cross a restart',
      () async {
        final first = await play();
        await events.close();
        expect(await first.done, SoundCompletion.failed);
        await pumpEventQueue();
        events = StreamController<AudioEvent>.broadcast();
        final next = await play();
        expect(starts, 2);
        expect(await first.pause(), PlaybackControlResult.ended);
        verifyNever(() => worker.send(any(that: isA<Pause>())));
        events.add(const Finished(3, length, SoundCompletion.finished));
        expect(await next.done, SoundCompletion.finished);
      },
    );

    test('a fault during status polling retires the connection', () async {
      final track = await play();
      events.add(const EngineLost());
      expect(await track.done, SoundCompletion.failed);
      await runtime.dispose();
      verify(worker.close).called(1);
    });

    test('transport errors resolve controls and release resources', () async {
      final track = await play();
      when(() => worker.send(any(that: isA<Pause>()))).thenThrow(
        StateError('port closed'),
      );
      when(() => worker.send(any(that: isA<Shutdown>()))).thenThrow(
        StateError('port closed'),
      );
      expect(await track.pause(), PlaybackControlResult.failed);
      expect(await track.done, SoundCompletion.failed);
      await runtime.dispose();
      verify(worker.close).called(1);
    });
  });

  group('playback', () {
    test('events and controls belong to one independent playhead', () async {
      const position = Duration(milliseconds: 430);
      const fade = Duration(milliseconds: 75);
      final started = await runtime.play('a', volume: .7, loop: true);
      final track = (started as SoundStarted).playback;
      expect(track.duration, length);
      expect(track.position, Duration.zero);
      expect(track.state, SoundState.playing);
      expect(await track.pause(), PlaybackControlResult.applied);
      events
        ..add(const Progress(3, position, SoundState.paused))
        ..add(const Finished(9, length, SoundCompletion.failed));
      await pumpEventQueue();
      expect(track.position, position);
      expect(track.state, SoundState.paused);
      expect(await track.seek(position), PlaybackControlResult.applied);
      expect(await track.resume(), PlaybackControlResult.applied);
      expect(
        await track.setVolume(.5, duration: fade),
        PlaybackControlResult.applied,
      );
      expect(await track.stop(fade: fade), PlaybackControlResult.applied);
      events.add(const Progress(3, position, SoundState.stopping));
      await pumpEventQueue();
      expect(track.state, SoundState.stopping);
      events
        ..add(const Finished(3, position, SoundCompletion.stopped))
        ..add(const Finished(3, length, SoundCompletion.finished));
      expect(await track.done, SoundCompletion.stopped);
      expect(track.state, SoundState.ended);
      expect(track.position, position);
      expect(await track.stop(), PlaybackControlResult.ended);
      final commands = verify(() => worker.send(captureAny())).captured;
      final clip = commands.whereType<Play>().single;
      expect(clip.loop, isTrue);
      expect(clip.volume, .7);
      expect(clip.path, 'a');
      expect(commands.whereType<Control>().map((e) => e.id), everyElement(3));
      expect(commands.whereType<Seek>().single.position, position);
      expect(commands.whereType<Gain>().single.volume, .5);
      expect(commands.whereType<Gain>().single.duration, fade);
      expect(commands.whereType<Stop>().single.fade, fade);
    });

    test('a rejected play does not allocate a handle', () async {
      when(() => worker.send(any(that: isA<Play>()))).thenAnswer(
        (_) async => const IsolateSucceeded(Rejected(SoundIssue.full)),
      );
      expect(await runtime.play('a'), skipped(SoundIssue.full));
      when(() => worker.send(any(that: isA<PrepareOutput>()))).thenAnswer(
        (_) async => const IsolateSucceeded(Rejected(SoundIssue.missing)),
      );
      expect(await runtime.play('missing'), skipped(SoundIssue.missing));
    });

    test(
      'withdrawal before or during startup never prepares the output',
      () async {
        final source = CancellationTokenSource()..cancel();
        expect(
          await runtime.play('a', cancellation: source.token),
          skipped(SoundIssue.cancelled),
        );
        expect(starts, 0);
        final waiting = CancellationTokenSource();
        final pending = runtime.play('a', cancellation: waiting.token);
        waiting.cancel();
        expect(await pending, skipped(SoundIssue.cancelled));
        verifyNever(() => worker.send(any(that: isA<PrepareOutput>())));
      },
    );

    test(
      'withdrawal while preparing hardware cannot start a playhead',
      () async {
        final pending = Completer<_Response>();
        when(() => worker.send(any(that: isA<PrepareOutput>()))).thenAnswer(
          (_) => pending.future,
        );
        final source = CancellationTokenSource();
        final queued = CancellationTokenSource();
        final first = runtime.play('old', cancellation: source.token);
        final second = runtime.play('old', cancellation: queued.token);
        await pumpEventQueue();
        source.cancel();
        queued.cancel();
        pending.complete(const IsolateSucceeded(OutputReady()));
        expect(await first, skipped(SoundIssue.cancelled));
        expect(await second, skipped(SoundIssue.cancelled));
        verify(() => worker.send(any(that: isA<PrepareOutput>()))).called(1);
        verifyNever(() => worker.send(any(that: isA<Play>())));
      },
    );

    test(
      'a stale handle retires before the next request reaches output',
      () async {
        final pending = Completer<_Response>();
        final stopping = Completer<_Response>();
        when(() => worker.send(any(that: isA<Play>()))).thenAnswer(
          (_) => pending.future,
        );
        when(() => worker.send(any(that: isA<Stop>()))).thenAnswer(
          (_) => stopping.future,
        );
        final source = CancellationTokenSource();
        final old = runtime.play('old end', cancellation: source.token);
        await pumpEventQueue();
        source.cancel();
        final next = runtime.play('new start');
        pending.complete(began);
        await pumpEventQueue();
        verify(() => worker.send(any(that: isA<Play>()))).called(1);
        events.add(const Finished(3, Duration.zero, SoundCompletion.stopped));
        stopping.complete(applied);
        expect(await old, skipped(SoundIssue.cancelled));
        expect(await next, isA<SoundStarted>());
        verifyInOrder([
          () => worker.send(any(that: isA<Stop>())),
          () => worker.send(any(that: isA<Play>())),
        ]);
      },
    );

    test('a play in flight cannot outlive shutdown', () async {
      final pending = Completer<_Response>();
      when(() => worker.send(any(that: isA<Play>()))).thenAnswer(
        (_) => pending.future,
      );
      final result = runtime.play('a');
      await pumpEventQueue();
      await runtime.dispose();
      pending.complete(began);
      expect(await result, skipped(SoundIssue.unavailable));
    });
  });

  group('duplex leases', () {
    test('competing and expired leases cannot start hardware', () async {
      final first = runtime.reserve();
      final second = runtime.reserve();
      expect(await second.check(), AudioCheck.unavailable);
      expect(await second.open(handsFree: true), isA<DuplexFailed>());
      await second.close();
      expect(starts, 0);
      expect(await first.check(), AudioCheck.available);
      expect(await first.open(handsFree: false), same(endpoint));
      expect(await first.open(handsFree: false), isA<DuplexFailed>());
      expect(await first.check(), AudioCheck.unavailable);
      final closed = first.close();
      expect(first.close(), same(closed));
      await closed;
      final next = runtime.reserve();
      expect(await next.open(handsFree: true), same(endpoint));
      await first.close();
      await runtime.dispose();
      final after = runtime.reserve();
      expect(await after.check(), AudioCheck.unavailable);
      final sent = verify(() => worker.send(captureAny())).captured;
      final opens = sent.whereType<Connect>().toList();
      expect(opens.map((request) => request.handsFree), [false, true]);
      expect(opens[0].lease, isNot(opens[1].lease));
      expect(
        sent.whereType<Disconnect>().map((request) => request.lease),
        opens.map((request) => request.lease),
      );
      expect(sent.last, isA<Shutdown>());
    });

    test('closing during startup cancels both check and activation', () async {
      final startup = Completer<_Spawned>();
      runtime = create(() => startup.future);
      final lease = runtime.reserve();
      final permission = lease.check();
      final opening = lease.open(handsFree: true);
      await lease.close();
      startup.complete(IsolateSpawnSucceeded(worker));
      expect(await permission, AudioCheck.unavailable);
      expect(await opening, isA<DuplexFailed>());
      verifyNever(() => worker.send(any(that: isA<Connect>())));
      verifyNever(() => worker.send(any(that: isA<Check>())));
    });

    test('a pending permission check cannot outlive revocation', () async {
      final gate = Completer<_Response>();
      when(
        () => worker.send(any(that: isA<Check>())),
      ).thenAnswer((_) => gate.future);
      final first = runtime.reserve();
      final check = first.check();
      await pumpEventQueue();
      await first.close();
      final second = runtime.reserve();
      final opening = second.open(handsFree: true);
      await pumpEventQueue();
      await second.close();
      gate.complete(const IsolateSucceeded(AudioCheck.available));
      expect(await check, AudioCheck.unavailable);
      expect(await opening, isA<DuplexFailed>());
      verifyNever(() => worker.send(any(that: isA<Connect>())));
    });

    test('access lost after model loading never starts hardware', () async {
      final lease = runtime.reserve();
      expect(await lease.check(), AudioCheck.available);
      when(() => worker.send(any(that: isA<Check>()))).thenAnswer(
        (_) async => const IsolateSucceeded(AudioCheck.blocked),
      );
      final failed = await lease.open(handsFree: true) as DuplexFailed;
      expect(failed.reason, AudioCheck.blocked);
      await lease.close();
      verifyNever(() => worker.send(any(that: isA<Connect>())));
    });

    test(
      'an in-flight token is revoked even if opening finishes late',
      () async {
        final gate = Completer<_Response>();
        when(
          () => worker.send(any(that: isA<Connect>())),
        ).thenAnswer((_) => gate.future);
        final lease = runtime.reserve();
        final opening = lease.open(handsFree: true);
        await pumpEventQueue();
        await lease.close();
        gate.complete(const IsolateSucceeded(endpoint));
        expect(await opening, isA<DuplexFailed>());
        verifyInOrder([
          () => worker.send(any(that: isA<Connect>())),
          () => worker.send(any(that: isA<Disconnect>())),
        ]);
      },
    );

    test('failed disconnect holds ownership until worker exit', () async {
      final exit = Completer<void>();
      when(worker.close).thenAnswer((_) => exit.future);
      when(() => worker.send(any(that: isA<Disconnect>()))).thenAnswer(
        (_) async => const IsolateWorkerClosed(),
      );
      final lease = runtime.reserve();
      expect(await lease.open(handsFree: true), same(endpoint));
      var completed = false;
      final release = lease.close().then((_) => completed = true);
      await pumpEventQueue();
      expect(completed, isFalse);
      expect(await runtime.reserve().check(), AudioCheck.unavailable);
      exit.complete();
      await release;
      expect(completed, isTrue);
      verify(worker.close).called(1);
    });
  });
}
