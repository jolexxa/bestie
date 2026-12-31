import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:ffi/ffi.dart';
import 'package:file/local.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:path/path.dart' as p;
import 'package:sound_effects_client/sound_effects_client.dart';

import 'helpers.dart';

const _frames = 480;
const _blocks = 20;
const _length = _blocks * _frames;

/// Verify the host's actual callback and sound assets without opening devices.
void verifyMixer({String? release, bool benchmark = false}) {
  final target = hostAssetSubdir();
  final directories = target.split('/');
  final platform = switch (target) {
    'macos/arm64' => macOSAppAssets,
    'linux/x64' => linuxAppAssets,
    'windows/x64' => windowsAppAssets,
    _ => throw UnsupportedError(target),
  };
  final resolver = AppAssetResolver(
    bundled: release != null,
    fileSystem: const LocalFileSystem(),
    executableDir: release == null ? '' : p.absolute(release, 'bin'),
    repoRoot: repoRoot().path,
    platformDir: directories.first,
    archDir: directories.last,
  );
  final paths = platform.audio.resolve(resolver);
  using((arena) {
    final library = DynamicLibrary.open(paths.miniaudio);
    arena.onReleaseAll(library.close);
    final bindings = MiniaudioBindings(library);
    final clip = _load(bindings, arena, _wave(), 'synthetic clip');
    final fixture = _Fixture(bindings, arena, handsFree: true);
    fixture.controls(clip);
    for (final sound in SoundEffect.values) {
      final file = File(p.join(paths.sounds, sound.fileName));
      final bytes = file.readAsBytesSync();
      final cue = _load(bindings, arena, bytes, file.path);
      fixture.verifyCue(sound, cue, _pcm(bytes));
    }
    fixture.overlap(clip);
    fixture.revoke();
    _Fixture(bindings, arena, handsFree: false).suppression(clip);
    stdout.writeln('Verified the mixer, duplex stream and bundled sounds.');
    if (benchmark) {
      for (final sources in [2, 4, 8]) {
        using((trial) {
          _Fixture(bindings, trial, handsFree: true).measure(clip, sources);
        });
      }
    }
  });
}

NativeClip _load(
  MiniaudioBindings bindings,
  Arena arena,
  Uint8List bytes,
  String name,
) {
  final clip = NativeClip.load(bindings, arena, bytes);
  if (clip == null) throw StateError('Could not decode $name.');
  return clip;
}

// Two constant halves of opposite polarity make stale samples after a seek
// or at a loop boundary visible even when the reported playhead is correct.
Uint8List _wave() {
  final bytes = Uint8List(44 + 2 * _length)
    ..setAll(0, 'RIFF'.codeUnits)
    ..setAll(8, 'WAVEfmt '.codeUnits)
    ..setAll(36, 'data'.codeUnits);
  final wav = ByteData.sublistView(bytes)
    ..setUint32(4, bytes.length - 8, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, 48000, Endian.little)
    ..setUint32(28, 96000, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(40, 2 * _length, Endian.little);
  for (var i = 0; i < _length; i++) {
    wav.setInt16(44 + i * 2, i < _length ~/ 2 ? 8192 : -8192, Endian.little);
  }
  return bytes;
}

// Skip optional RIFF metadata to compare playback with the original PCM.
ByteData _pcm(Uint8List bytes) {
  final wav = ByteData.sublistView(bytes);
  var offset = 12;
  while (offset + 8 <= bytes.length) {
    final size = wav.getUint32(offset + 4, Endian.little);
    if (String.fromCharCodes(bytes, offset, offset + 4) == 'data') {
      return ByteData.sublistView(bytes, offset + 8, offset + 8 + size);
    }
    offset += 8 + size + (size & 1);
  }
  throw StateError('Missing PCM data.');
}

void _check(bool valid, String message) {
  if (!valid) throw StateError(message);
}

final class _Fixture {
  _Fixture(this.bindings, this.arena, {required bool handsFree})
    : mixer = NativeMixer(bindings, arena),
      input = arena<Float>(_frames),
      output = arena<Float>(_frames),
      capture = arena<Float>(_frames),
      reference = arena<Float>(_frames),
      speech = arena<Float>(_frames) {
    token = mixer.share(handsFree: handsFree);
    _check(token != 0, 'Could not share the duplex stream.');
    stream = DuplexDevice.claim(bindings, arena, token: token);
    input.asTypedList(_frames).fillRange(0, _frames, .125);
    speech.asTypedList(_frames).fillRange(0, _frames, .875);
  }

  final MiniaudioBindings bindings;
  final Arena arena;
  final NativeMixer mixer;
  final Pointer<Float> input;
  final Pointer<Float> output;
  final Pointer<Float> capture;
  final Pointer<Float> reference;
  final Pointer<Float> speech;
  late final int token;
  late final DuplexEndpoint stream;

  void transfer({bool muted = false}) {
    _check(mixer.device.transfer(input, output, _frames), 'Transfer failed.');
    _check(stream.read(capture, reference, _frames), 'Missing captured block.');
    for (var i = 0; i < _frames; i++) {
      if (capture[i] != (muted ? 0 : input[i]) ||
          reference.cast<Uint32>()[i] != output.cast<Uint32>()[i]) {
        throw StateError(
          'Capture or post-mix reference mismatch at sample $i.',
        );
      }
    }
  }

  void expectBlock(double value, String step, {bool muted = false}) {
    transfer(muted: muted);
    for (var i = 0; i < _frames; i++) {
      if (output[i] != value) {
        throw StateError('$step sample $i expected $value, got ${output[i]}.');
      }
    }
  }

  void queueSpeech() {
    _check(stream.write(speech, _frames) == _frames, 'Speech queue full.');
  }

  void controls(NativeClip clip) {
    final first = mixer.play(clip, volume: .5, loop: false);
    final second = mixer.play(clip, volume: .25, loop: true);
    _check(first != 0 && second != 0 && first != second, 'Missing playheads.');
    expectBlock(.1875, 'Overlapping tracks', muted: true);
    stream.setMuted(muted: false);
    queueSpeech();
    expectBlock(1, 'Clipped mix');
    queueSpeech();
    stream.flush();
    expectBlock(.1875, 'Speech flush');
    _check(mixer.pause(second), 'Pause failed.');
    expectBlock(.125, 'Paused second track');
    _check(mixer.track(second)?.position == 3 * _frames, 'Playhead advanced.');
    _check(mixer.seek(second, _length - _frames), 'Seek failed.');
    _check(mixer.resume(second), 'Resume failed.');
    expectBlock(.0625, 'Seek to final block');
    expectBlock(.1875, 'Loop boundary');
    _check(mixer.track(second)?.position == _frames, 'Wrong loop position.');
    _check(mixer.gain(second, .5, _frames ~/ 2), 'Gain failed.');
    transfer();
    _check(
      output[0] < output[120] &&
          output[120] < output[240] &&
          output[479] == .25,
      'Incorrect gain ramp.',
    );
    _check(mixer.stop(second, _frames ~/ 2), 'Fade failed.');
    transfer();
    _check(
      output[0] > output[120] &&
          output[120] > output[240] &&
          output[479] == .125,
      'Incorrect fade.',
    );
    expectBlock(.125, 'First track after fade');
    mixer.retire(second);
    _check(mixer.track(second) == null, 'Retired track still addressable.');
    _check(mixer.stop(first, 0), 'Stop failed.');
    expectBlock(0, 'Stopped tracks');
    mixer.retire(first);
  }

  void verifyCue(SoundEffect sound, NativeClip clip, ByteData pcm) {
    final loop = sound == SoundEffect.callRing;
    final id = mixer.play(clip, volume: 1, loop: loop);
    final length = pcm.lengthInBytes ~/ 2;
    final total = length * (loop ? 2 : 1);
    final name = sound.fileName;
    _check(mixer.track(id)?.length == length, 'Incorrect length for $name.');
    var audible = false;
    for (var offset = 0; offset < total; offset += _frames) {
      transfer();
      for (var i = 0; i < _frames; i++) {
        final position = offset + i;
        final expected = !loop && position >= length
            ? 0
            : pcm.getInt16((position % length) * 2, Endian.little) / 32768;
        if (output[i] != expected) {
          throw StateError('$name differs from its WAV at frame $position.');
        }
        if (output[i] != 0) audible = true;
      }
    }
    _check(audible, 'Silent cue: $name.');
    if (loop) {
      _check(mixer.stop(id, 0), 'Could not stop $name.');
    } else {
      _check(mixer.track(id)?.position == length, 'Incomplete cue: $name.');
    }
    mixer.retire(id);
  }

  void overlap(NativeClip clip) {
    final ids = _loops(clip, 7);
    _check(
      mixer.play(clip, volume: 1, loop: true) == 0,
      'Track limit ignored.',
    );
    // Wrap both queues repeatedly while effects run through speech interrupts.
    for (var block = 0; block < 1000; block++) {
      final cancel = block.isEven;
      queueSpeech();
      if (cancel) stream.flush();
      final positive = block % _blocks < _blocks ~/ 2;
      final effects = ids.length * .25 * (positive ? .25 : -.25);
      final value = cancel ? effects : (effects + .875).clamp(-1.0, 1.0);
      expectBlock(value, 'Full mixer block $block');
    }
    _check(
      stream.refresh() &&
          stream.status.lost_frames == 0 &&
          stream.status.queued == 0,
      'Lost capture or undrained speech.',
    );
    for (final id in ids) {
      mixer.retire(id);
    }
  }

  List<int> _loops(NativeClip clip, int count) => List.generate(count, (_) {
    final id = mixer.play(clip, volume: .25, loop: true);
    _check(id != 0, 'Could not start $count simultaneous effects.');
    return id;
  });

  void suppression(NativeClip clip) {
    final id = mixer.play(clip, volume: 1, loop: true);
    stream.setMuted(muted: false);
    _check(mixer.suppressed, 'Unfiltered talk did not suppress output.');
    _check(mixer.play(clip, volume: 1, loop: false) == 0, 'Cue during talk.');
    queueSpeech();
    expectBlock(0, 'Suppressed speech and effects');
    stream.flush();
    stream.setMuted(muted: true);
    expectBlock(.25, 'Effects after talk', muted: true);
    mixer.retire(id);
  }

  void revoke() {
    _expectInvalid(token);
    mixer.idle();
    _check(
      !stream.refresh() && stream.write(speech, _frames) == 0,
      'Revoked stream still accepts speech.',
    );
    final pending = mixer.share(handsFree: true);
    _check(pending != 0, 'Could not reserve a new stream.');
    mixer.idle();
    _expectInvalid(pending);
  }

  void _expectInvalid(int token) {
    try {
      DuplexDevice.claim(bindings, arena, token: token);
    } on StateError {
      return;
    }
    throw StateError('Reused or revoked token accepted.');
  }

  void measure(NativeClip clip, int sources) {
    _loops(clip, sources - 1);
    stream.setMuted(muted: false);
    final ticks = List<int>.filled(20000, 0);
    final clock = Stopwatch()..start();
    // Only the callback is timed. Feed speech and drain capture between calls.
    for (var i = -1000; i < ticks.length; i++) {
      queueSpeech();
      final before = clock.elapsedTicks;
      final ok = mixer.device.transfer(input, output, _frames);
      final elapsed = clock.elapsedTicks - before;
      _check(
        ok && stream.read(capture, reference, _frames),
        'Benchmark transfer failed.',
      );
      if (i >= 0) ticks[i] = elapsed;
    }
    clock.stop();
    ticks.sort();
    String timing(int ticks) {
      final us = ticks * Duration.microsecondsPerSecond / clock.frequency;
      return '${us.toStringAsFixed(2)} us (${(us / 100).toStringAsFixed(3)}%)';
    }

    final p99 = ticks[ticks.length * 99 ~/ 100 - 1];
    stdout.writeln(
      '$sources sources, ${ticks.length} callbacks, 10 ms budget: '
      'p99 ${timing(p99)}, worst ${timing(ticks.last)}',
    );
  }
}
