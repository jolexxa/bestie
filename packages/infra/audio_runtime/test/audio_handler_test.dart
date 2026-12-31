import 'dart:ffi';
import 'dart:typed_data';

import 'package:audio_protocol/audio_protocol.dart';
import 'package:audio_runtime/src/audio_handler.dart';
import 'package:audio_runtime/src/commands.dart';
import 'package:audio_runtime/src/native_audio.dart';
import 'package:cancellation/cancellation.dart';
import 'package:fake_async/fake_async.dart';
import 'package:ffi/ffi.dart';
import 'package:file/file.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Audio extends Mock implements NativeAudio {}

class _Mixer extends Mock implements NativeMixer {}

class _Device extends Mock implements DuplexDevice {}

class _Clip extends Mock implements NativeClip {}

class _Events extends Mock implements IsolateEventSink {}

class _Files extends Mock implements FileSystem {}

class _File extends Mock implements File {}

class _Bindings extends Mock implements MiniaudioBindings {}

void main() {
  const start = Initialize('native');
  const play = Play('a.wav', loop: true, volume: .7);
  const prepare = PrepareOutput(play);
  const duplex = Connect(9, handsFree: true);
  const detach = Disconnect(9);
  const step = Duration(milliseconds: 20);
  const fade = Duration(milliseconds: 80);
  const negative = Duration(microseconds: -1);
  const applied = PlaybackControlResult.applied;
  const invalid = PlaybackControlResult.invalid;

  late _Audio audio;
  late _Mixer mixer;
  late _Device device;
  late _Clip clip;
  late _File file;
  late _Files files;
  late Arena arena;
  late AudioHandler handler;
  late IsolateRequestContext context;
  late List<AudioEvent> events;
  late bestie_ma_levels levels;
  late bestie_ma_track_info info;
  late int releases;

  T send<T extends Object>(AudioCommand<T> command) =>
      handler.handle(command, context) as T;

  int playNative() => mixer.play(clip, volume: .7, loop: true);

  Accepted begin() {
    expect(send(prepare), isA<OutputReady>());
    return send(play) as Accepted;
  }

  Matcher rejected(SoundIssue issue) =>
      isA<Rejected>().having((e) => e.issue, 'reason', issue);

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(nullptr.cast<Uint8>());
  });
  setUp(() {
    arena = Arena();
    audio = _Audio();
    mixer = _Mixer();
    device = _Device();
    clip = _Clip();
    file = _File();
    files = _Files();
    events = [];
    releases = 0;
    final sink = _Events();
    when(() => sink.emit(any())).thenAnswer((call) {
      events.add(call.positionalArguments.single as AudioEvent);
    });
    context = IsolateRequestContext(
      cancellationToken: CancellationToken.none,
      events: sink,
    );
    when(() => files.file('a.wav')).thenReturn(file);
    when(file.readAsBytesSync).thenReturn(Uint8List.fromList([1, 2, 3]));
    when(() => audio.decode(any())).thenReturn(clip);
    when(() => audio.mixer).thenReturn(mixer);
    when(() => mixer.device).thenReturn(device);
    when(() => mixer.suppressed).thenReturn(false);
    when(mixer.outputOnly).thenReturn(0);
    when(() => mixer.share(handsFree: true)).thenReturn(11);
    when(() => device.microphoneBlocked).thenReturn(false);
    when(device.start).thenReturn(0);
    when(device.refresh).thenReturn(true);
    when(() => device.inputName).thenReturn('Headset');
    when(() => device.outputName).thenReturn('Speakers');
    levels = arena<bestie_ma_levels>().ref;
    info = arena<bestie_ma_track_info>().ref..length = 48000;
    when(() => device.status).thenReturn(levels);
    when(playNative).thenReturn(7);
    when(() => mixer.track(7)).thenReturn(info);
    handler = AudioHandler(
      files: files,
      open: (path, scope) {
        expect(path, 'native');
        scope.onReleaseAll(() => releases++);
        return audio;
      },
    );
    expect(send(start), AudioPreparationResult.ready);
  });

  tearDown(() {
    send(const Shutdown());
    arena.releaseAll();
  });

  group('asset lifetime', () {
    test('the binding owns decoded clips and the engine in one arena', () {
      final bindings = _Bindings();
      final engine = Pointer<Void>.fromAddress(1);
      final samples = Pointer<Void>.fromAddress(2);
      when(() => bindings.bestie_ma_create(true)).thenReturn(engine);
      when(() => bindings.bestie_ma_clip(any(), 1)).thenReturn(samples);
      using((scope) {
        final native = NativeAudio(bindings, scope);
        expect(native.decode(Uint8List(1)), isNotNull);
      });
      verify(() => bindings.bestie_ma_free_clip(samples)).called(1);
      verify(() => bindings.bestie_ma_close(engine)).called(1);
    });

    test('startup failure releases partial native allocations', () {
      final broken = AudioHandler(
        open: (_, scope) {
          scope.onReleaseAll(() => releases++);
          throw StateError('incompatible');
        },
      );
      expect(broken.handle(start, context), AudioPreparationResult.unavailable);
      expect(releases, 1);
      expect(broken.handle(prepare, context), rejected(SoundIssue.unavailable));
      expect(broken.handle(const Check(), context), AudioCheck.unavailable);
      expect(broken.handle(duplex, context), isA<DuplexFailed>());
      expect(broken.handle(detach, context), isFalse);
      expect(
        broken.handle(const Preload([]), context),
        AudioPreparationResult.unavailable,
      );
      expect(broken.handle(const Shutdown(), context), isTrue);
    });

    test('preloading reads a valid file once without touching devices', () {
      expect(send(start), AudioPreparationResult.ready);
      expect(
        send(const Preload(['a.wav', 'a.wav'])),
        AudioPreparationResult.ready,
      );
      verify(file.readAsBytesSync).called(1);
      verify(() => audio.decode(any())).called(1);
      verifyZeroInteractions(mixer);
      verifyZeroInteractions(device);
      expect(send(const Shutdown()), isTrue);
      expect(send(const Shutdown()), isTrue);
      expect(releases, 1);
    });

    test('a missing or malformed file never poisons other sounds', () {
      final unknown = _File();
      when(() => files.file('missing')).thenReturn(unknown);
      when(unknown.readAsBytesSync).thenThrow(const FileSystemException());
      const missing = PrepareOutput(Play('missing', loop: false, volume: 1));
      expect(send(missing), rejected(SoundIssue.missing));
      when(() => audio.decode(any())).thenReturn(null);
      expect(send(prepare), rejected(SoundIssue.invalid));
      when(() => audio.decode(any())).thenReturn(clip);
      expect(
        send(const Preload(['missing', 'a.wav'])),
        AudioPreparationResult.incomplete,
      );
      expect(send(const Preload(['a.wav'])), AudioPreparationResult.ready);
      expect(send(missing.request), rejected(SoundIssue.missing));
      verify(file.readAsBytesSync).called(2);
      verifyNever(mixer.outputOnly);
    });

    test('invalid gain and an unfiltered open mic reject before output', () {
      for (final volume in [-.1, 1.1, double.nan, double.infinity]) {
        final request = Play('a.wav', loop: false, volume: volume);
        expect(send(PrepareOutput(request)), rejected(SoundIssue.invalid));
      }
      when(() => mixer.suppressed).thenReturn(true);
      expect(send(prepare), rejected(SoundIssue.suppressed));
      verifyNever(file.readAsBytesSync);
      verifyNever(mixer.outputOnly);
    });
  });

  group('default devices', () {
    test('permission denial is distinct from device failure', () {
      when(() => device.microphoneBlocked).thenReturn(true);
      expect(send(const Check()), AudioCheck.blocked);
      expect((send(duplex) as DuplexFailed).reason, AudioCheck.blocked);
      verifyNever(device.start);
      when(() => device.microphoneBlocked).thenReturn(false);
      expect(send(const Check()), AudioCheck.available);
      when(device.start).thenReturn(DuplexDevice.accessDenied);
      expect((send(duplex) as DuplexFailed).reason, AudioCheck.blocked);
      when(device.start).thenReturn(-1);
      expect((send(duplex) as DuplexFailed).reason, AudioCheck.unavailable);
      verifyNever(() => mixer.share(handsFree: true));
      verifyNever(mixer.outputOnly);
    });

    test('a failed token publication cannot leave the mic running', () {
      when(() => mixer.share(handsFree: true)).thenReturn(0);
      expect((send(duplex) as DuplexFailed).reason, AudioCheck.unavailable);
      verify(mixer.idle).called(1);
    });

    test('the first effect never requests the microphone', () {
      fakeAsync((time) {
        expect(send(prepare), isA<OutputReady>());
        verify(mixer.outputOnly).called(1);
        verifyZeroInteractions(device);
        verifyNever(playNative);
        time.elapse(const Duration(milliseconds: 200));
        verify(mixer.idle).called(1);
        expect(time.periodicTimerCount, 0);
      });
    });

    test('an existing playhead survives both directions of a route change', () {
      fakeAsync((time) {
        final active = begin();
        expect(active.duration, const Duration(seconds: 1));
        expect(active.id, 7);
        final opened = send(duplex) as DuplexOpened;
        expect(opened.token, 11);
        expect(opened.adapterPath, 'native');
        expect(opened.inputName, 'Headset');
        expect(opened.outputName, 'Speakers');
        expect(send(const Connect(10, handsFree: false)), isA<DuplexFailed>());
        expect(send(const Disconnect(10)), isTrue);
        expect(send(detach), isTrue);
        verifyInOrder([
          mixer.outputOnly,
          playNative,
          mixer.idle,
          device.start,
          () => mixer.share(handsFree: true),
          mixer.idle,
          mixer.outputOnly,
        ]);
        time.elapse(step);
        verifyNever(() => mixer.retire(7));
        expect(events, isEmpty);
      });
    });

    test('failed duplex activation restores output for existing tracks', () {
      begin();
      when(device.start).thenReturn(-1);
      expect(send(duplex), isA<DuplexFailed>());
      verify(mixer.outputOnly).called(2);
      verifyNever(() => mixer.retire(7));
    });

    test('output failure does not cause an implicit retry or prompt', () {
      when(mixer.outputOnly).thenReturn(-1);
      expect(send(prepare), rejected(SoundIssue.unavailable));
      verifyNever(device.start);
      verifyNever(playNative);
    });

    test('failure to reopen output settles tracks but releases capture', () {
      begin();
      expect(send(duplex), isA<DuplexOpened>());
      when(mixer.outputOnly).thenReturn(-1);
      expect(send(detach), isTrue);
      expect((events.single as Finished).completion, SoundCompletion.failed);
      verify(() => mixer.retire(7)).called(1);
    });

    test('each lease reads fresh route names and pins the echo policy', () {
      fakeAsync((time) {
        expect(send(duplex), isA<DuplexOpened>());
        time.elapse(const Duration(milliseconds: 300));
        verifyNever(mixer.idle);
        expect(send(detach), isTrue);
        expect(time.periodicTimerCount, 0);
        when(() => device.inputName).thenReturn('New microphone');
        when(() => mixer.share(handsFree: false)).thenReturn(12);
        final next = send(const Connect(10, handsFree: false)) as DuplexOpened;
        expect(next.inputName, 'New microphone');
        expect(next.token, 12);
        verifyNever(mixer.outputOnly);
      });
    });
  });

  group('independent tracks', () {
    test('a full mixer or an expired clip never produces a handle', () {
      expect(send(prepare), isA<OutputReady>());
      when(playNative).thenReturn(0);
      expect(send(play), rejected(SoundIssue.full));
      when(playNative).thenReturn(7);
      when(() => mixer.track(7)).thenReturn(null);
      expect(send(play), rejected(SoundIssue.unavailable));
      verify(() => mixer.retire(7)).called(1);
      expect(send(const Pause(7)), PlaybackControlResult.ended);
    });

    test('Talk mode can suppress a prepared but uncommitted cue', () {
      expect(send(prepare), isA<OutputReady>());
      when(() => mixer.suppressed).thenReturn(true);
      expect(send(play), rejected(SoundIssue.suppressed));
      verifyNever(playNative);
    });

    test('progress is reported only on change and ends exactly once', () {
      fakeAsync((time) {
        begin();
        info.position = 960;
        time.elapse(const Duration(milliseconds: 100));
        final progress = events.single as Progress;
        expect(progress.id, 7);
        expect(progress.position, step);
        expect(progress.state, SoundState.playing);
        info
          ..position = 48000
          ..state = 3;
        time.elapse(const Duration(milliseconds: 120));
        expect(events, hasLength(2));
        final finished = events.last as Finished;
        expect(finished.position, const Duration(seconds: 1));
        expect(finished.completion, SoundCompletion.finished);
        expect(send(const Resume(7)), PlaybackControlResult.ended);
        verifyNever(mixer.idle);
        time.elapse(const Duration(milliseconds: 100));
        verify(mixer.idle).called(1);
        verify(() => mixer.retire(7)).called(1);
      });
    });

    test('a very short adjacent effect gets its own full drain', () {
      fakeAsync((time) {
        begin();
        info.state = 3;
        time.elapse(const Duration(milliseconds: 140));
        info.state = 0;
        begin();
        info.state = 3;
        time.elapse(const Duration(milliseconds: 100));
        verifyNever(mixer.idle);
        time.elapse(const Duration(milliseconds: 100));
        verify(mixer.idle).called(1);
        verify(mixer.outputOnly).called(1);
      });
    });

    test('pause releases idle hardware and seek does not reopen it', () {
      fakeAsync((time) {
        begin();
        when(() => mixer.pause(7)).thenAnswer((_) {
          info.state = 1;
          return true;
        });
        when(() => mixer.seek(7, 960)).thenAnswer((_) {
          info.position = 960;
          return true;
        });
        when(() => mixer.resume(7)).thenAnswer((_) {
          info.state = 0;
          return true;
        });
        expect(send(const Pause(7)), applied);
        expect((events.single as Progress).state, SoundState.paused);
        time.elapse(const Duration(milliseconds: 200));
        expect(time.periodicTimerCount, 0);
        verify(mixer.idle).called(1);
        expect(send(const Seek(7, step)), applied);
        expect((events.last as Progress).position, step);
        expect((events.last as Progress).state, SoundState.paused);
        verify(mixer.outputOnly).called(1);
        when(() => mixer.suppressed).thenReturn(true);
        expect(send(const Resume(7)), invalid);
        verifyNever(() => mixer.resume(7));
        when(() => mixer.suppressed).thenReturn(false);
        expect(send(const Resume(7)), applied);
        expect((events.last as Progress).state, SoundState.playing);
        verify(mixer.outputOnly).called(1);
      });
    });

    test('ramps and fades are scoped to one playhead in frames', () {
      fakeAsync((time) {
        begin();
        when(() => mixer.gain(7, .3, 960)).thenReturn(true);
        expect(send(const Gain(7, .3, step)), applied);
        when(() => mixer.stop(7, 3840)).thenAnswer((_) {
          info.state = 2;
          return true;
        });
        expect(send(const Stop(7, fade)), applied);
        expect((events.single as Progress).state, SoundState.stopping);
        info.state = 3;
        time.elapse(step);
        expect((events.last as Finished).completion, SoundCompletion.stopped);
        verify(() => mixer.retire(7)).called(1);
      });
    });

    test('stop never waits on a paused or immediate fade', () {
      begin();
      info.state = 1;
      when(() => mixer.stop(7, 3840)).thenReturn(true);
      expect(send(const Stop(7, fade)), applied);
      expect((events.last as Finished).completion, SoundCompletion.stopped);
      info.state = 0;
      begin();
      when(() => mixer.stop(7, 0)).thenReturn(true);
      expect(send(const Stop(7, Duration.zero)), applied);
      expect(events.whereType<Finished>(), hasLength(2));
    });

    test('invalid controls do not consume or finish an existing track', () {
      begin();
      when(() => mixer.pause(7)).thenReturn(false);
      when(() => mixer.resume(7)).thenReturn(false);
      when(() => mixer.gain(7, 2, 0)).thenReturn(false);
      when(() => mixer.seek(7, 48000)).thenReturn(false);
      when(() => mixer.stop(7, 960)).thenReturn(false);
      for (final command in const <Control>[
        Pause(7),
        Resume(7),
        Seek(7, negative),
        Seek(7, Duration(seconds: 1)),
        Stop(7, negative),
        Stop(7, step),
        Gain(7, 2, Duration.zero),
        Gain(7, .7, Duration(days: 2)),
      ]) {
        expect(send(command), invalid);
      }
      expect(events, isEmpty);
      verifyNever(() => mixer.retire(7));
    });

    test('a failure while resuming settles the paused track', () {
      fakeAsync((time) {
        begin();
        info.state = 1;
        time.elapse(const Duration(milliseconds: 240));
        when(() => mixer.resume(7)).thenAnswer((_) {
          info.state = 0;
          return true;
        });
        when(mixer.outputOnly).thenReturn(-1);
        expect(send(const Resume(7)), PlaybackControlResult.failed);
        expect((events.last as Finished).completion, SoundCompletion.failed);
      });
    });

    test('a missing or corrupt native cursor cannot leave a loop active', () {
      begin();
      info.state = 19;
      expect(send(const Resume(7)), PlaybackControlResult.ended);
      info.state = 0;
      begin();
      when(() => mixer.track(7)).thenReturn(null);
      expect(send(const Pause(7)), PlaybackControlResult.ended);
      expect(events.whereType<Finished>().map((e) => e.completion), [
        SoundCompletion.failed,
        SoundCompletion.failed,
      ]);
    });
  });

  group('loss and teardown', () {
    test('a device lost between preparation and admission is not accepted', () {
      fakeAsync((time) {
        expect(send(prepare), isA<OutputReady>());
        when(device.refresh).thenReturn(false);
        time.elapse(step);
        when(mixer.outputOnly).thenReturn(-1);
        expect(send(play), rejected(SoundIssue.unavailable));
        verify(() => mixer.retire(7)).called(1);
      });
    });

    test('only a stalled device fails the watchdog', () {
      fakeAsync((time) {
        begin();
        for (var i = 0; i < 4; i++) {
          time.elapse(const Duration(seconds: 1));
          levels.position += 48000;
        }
        expect(events, isEmpty);
        time.elapse(const Duration(milliseconds: 2100));
        expect((events.single as Finished).completion, SoundCompletion.failed);
        expect(time.periodicTimerCount, 0);
        verify(mixer.idle).called(1);
        expect(send(prepare), isA<OutputReady>());
      });
    });

    test('an unexpected callback monitor failure revokes and releases', () {
      fakeAsync((time) {
        begin();
        when(device.refresh).thenThrow(StateError('native failure'));
        time.elapse(step);
        expect(time.periodicTimerCount, 0);
        expect((events.first as Finished).completion, SoundCompletion.failed);
        expect(events.last, isA<EngineLost>());
        expect(releases, 1);
        expect(send(prepare), rejected(SoundIssue.unavailable));
        verify(mixer.idle).called(1);
      });
    });

    test('even failed hardware cleanup must release the owning arena', () {
      begin();
      when(mixer.idle).thenThrow(StateError('teardown failure'));
      expect(send(const Shutdown()), isFalse);
      expect(releases, 1);
      expect(send(const Shutdown()), isTrue);
      expect(releases, 1);
    });
  });
}
