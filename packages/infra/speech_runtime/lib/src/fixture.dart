import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/src/audio_loop.dart';
import 'package:speech_runtime/src/native_speech.dart';
import 'package:speech_runtime/src/requests.dart';

const _frame = 480;

/// Exercise the native queues without opening a hardware device.
Future<SpeechVerificationResult> runFixture(
  Verify request,
  NativeSpeech native,
) async {
  native.verifyAdapter(request.libraries.nemo);
  _verifyEcho(request.libraries, native);
  if (request.models case final models?) {
    await _roundTrip(
      SpeechConfiguration(
        sessionId: 1,
        generation: 1,
        muted: true,
        libraries: request.libraries,
        models: models,
      ),
      native,
    );
  }
  return const SpeechVerified();
}

/// A 40 ms return path, two later reflections and ~21 ppm clock drift.
final class _Room {
  final _history = Float32List(12 * _frame);
  int _position = 0;
  double _tap(int position, int delay) {
    final index = position - delay;
    return _history[index % _history.length];
  }

  void microphone(
    Pointer<Float> input, {
    Pointer<Float>? near,
    double speakerGain = 1,
  }) {
    for (var i = 0; i < _frame; i++) {
      final position = _position + i;
      final drift = position / 48000;
      final offset = position - drift.floor();
      final mix = drift - drift.floor();
      double delayed(int delay) =>
          (1 - mix) * _tap(offset, delay) + mix * _tap(offset - 1, delay);
      input[i] =
          speakerGain *
              (0.42 * delayed(1920) +
                  0.15 * delayed(3216) -
                  0.06 * delayed(4512)) +
          (near?[i] ?? 0);
    }
  }

  void speakers(Pointer<Float> rendered) {
    _history.setRange(
      _position % _history.length,
      _position % _history.length + _frame,
      rendered.asTypedList(_frame),
    );
    _position += _frame;
  }
}

double _energy(Pointer<Float> samples) {
  var power = 0.0;
  for (var i = 0; i < _frame; i++) {
    power += samples[i] * samples[i];
  }
  return power;
}

void _verifyEcho(SpeechLibraries libraries, NativeSpeech native) {
  using((arena) {
    final device = native.device(libraries.miniaudio, arena, muted: true);
    final processor = native.echo(libraries.webrtc, arena);
    final random = Random(53);
    final room = _Room();
    final source = arena<Float>(_frame);
    final input = arena<Float>(_frame);
    final rendered = arena<Float>(_frame);
    final capture = arena<Float>(_frame);
    final reference = arena<Float>(_frame);
    final near = arena<Float>(_frame);
    var before = 0.0;
    var after = 0.0;
    var both = 0.0;
    var loud = 0;
    for (var i = 0; i < 600; i++) {
      if (i == 1) device.setMuted(muted: false);
      for (var j = 0; j < _frame; j++) {
        source[j] = (random.nextDouble() - 0.5) * 0.25;
        near[j] = 0.15 * sin(2 * pi * 323 * (i * _frame + j) / 48000);
      }
      room.microphone(input, near: i == 0 || i >= 500 ? near : null);
      if (device.write(source, _frame) != _frame ||
          !device.transfer(input, rendered, _frame) ||
          !device.read(capture, reference, _frame)) {
        throw StateError('Duplex transfer failed at frame $i');
      }
      for (var j = 0; j < _frame; j++) {
        if (capture[j] != (i == 0 ? 0 : input[j]) ||
            reference[j] != rendered[j] ||
            rendered[j] != source[j]) {
          throw StateError('Capture or reference mismatch at frame $i');
        }
      }
      room.speakers(rendered);
      if (!processor.process(reference, capture, 40)) {
        throw StateError('Echo processing failed at frame $i');
      }
      if (i >= 250 && i < 500) {
        final energy = _energy(capture);
        before += _energy(input);
        after += energy;
        loud = sqrt(energy / _frame) >= 0.012 ? loud + 1 : 0;
        if (loud >= 3) throw StateError('Playback triggered an onset.');
      } else if (i >= 510) {
        both += _energy(capture);
      }
    }
    final ratio = after / before;
    if (!ratio.isFinite || ratio >= 0.25 || !processor.reset()) {
      throw StateError('Insufficient echo cancellation (residual $ratio).');
    }
    if (!both.isFinite || both / (90 * _frame) < 0.001) {
      throw StateError('Echo cancellation suppressed near-end audio.');
    }
  });
}

final class _FixtureEvents implements IsolateEventSink {
  bool recording = false;
  bool finished = false;
  bool responding = false;
  bool interrupted = false;
  bool onset = false;
  String transcript = '';

  @override
  void emit(Object? event) {
    if (event is PlaybackStarted) {
      if (event.replyId == 1) recording = true;
      if (event.replyId == 2) responding = true;
    }
    if (event is PlaybackFinished) finished = true;
    if (event is PlaybackInterrupted && event.replyId == 2) interrupted = true;
    if (event is SpeechOnset) onset = true;
    if (event is SpeechFinal) {
      transcript = '$transcript ${event.text}'.toLowerCase().trim();
    }
  }
}

Future<void> _roundTrip(
  SpeechConfiguration config,
  NativeSpeech native,
) => using((arena) async {
  // Keep the overlap between the two synthesized voices reproducible.
  final models = native.models(config, arena, synthesisSeed: 42);
  final filter = native.echo(config.libraries.webrtc, arena);
  final echo = EchoPolicy.filteredHandsFree(
    EchoFilter(
      (render, capture, _) => filter.process(render, capture, 40),
      filter.reset,
      filter.voiceProbability,
    ),
  );
  final device = native.device(
    config.libraries.miniaudio,
    arena,
    muted: echo.startsMuted(config),
  );
  final events = _FixtureEvents();
  final loop = AudioLoop(
    config,
    arena,
    events,
    device,
    models,
    echo,
    watchdog: Stopwatch(),
  );
  arena.onReleaseAll(loop.dispose);
  const capacity = 1500;
  final recorded = arena<Float>(_frame * capacity);
  final input = arena<Float>(_frame);
  final output = arena<Float>(_frame);
  final room = _Room();
  var samples = 0;
  var previousSilence = 0;
  var tail = 0;
  var offset = 0;
  var replyFrames = 0;
  var pause = 0;
  var silentAfterInterrupt = false;
  void speak(int id, String text) {
    final result = loop.speak(Speak(id, text));
    if (result is SpeakFailed) throw StateError(result.reason);
  }

  speak(1, 'The quick brown fox jumps over the lazy dog.');
  for (var i = 0; i < 12000; i++) {
    // Stretch only the synthetic clock under CPU contention. The live
    // callback never waits for the recognizer.
    if (models.pending > 64) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      continue;
    }
    final recording = !events.finished;
    final userTalking = replyFrames >= 150;
    Pointer<Float>? near;
    if (userTalking) {
      if (offset < samples) {
        near = recorded + offset;
        offset += _frame;
      } else {
        tail++;
      }
    }
    // A close talker at -20 dBFS with a -6 dB speaker gain. The
    // playback-only stress case uses the full gain return path.
    room.microphone(input, near: near, speakerGain: 0.5);
    if (!device.transfer(input, output, _frame)) {
      throw StateError('Synthetic duplex transfer failed.');
    }
    if (events.interrupted) {
      if (_energy(output) != 0) {
        throw StateError('Late output after interruption.');
      }
      silentAfterInterrupt = true;
    }
    room.speakers(output);
    loop.tick();
    if (!userTalking && events.onset) {
      throw StateError(
        'Playback caused a self-interruption at frame $i.',
      );
    }
    final silence = device.status.silence_frames;
    final played = _frame - (silence - previousSilence);
    previousSilence = silence;
    if (events.responding && played > 0) replyFrames++;
    if (recording && events.recording) {
      // Preserve the original utterance even when synthesis runs below
      // real time and the output callback pads a partial frame with zeros.
      if (samples + played + _frame > capacity * _frame) {
        throw StateError('Recording buffer full.');
      }
      recorded
          .asTypedList(_frame * capacity)
          .setRange(samples, samples + played, output.asTypedList(_frame));
      samples += played;
    }
    if (events.finished && ++pause == 60) {
      // Normalize the close talker independently of the loudspeaker.
      final voice = recorded.asTypedList(samples);
      if (voice.isNotEmpty) {
        final rms = sqrt(
          voice.fold<double>(0, (sum, x) => sum + x * x) / samples,
        );
        final gain = (0.1 / rms).clamp(0.5, 3.0);
        for (var k = 0; k < samples; k++) {
          voice[k] = (voice[k] * gain).clamp(-0.9, 0.9);
        }
      }
      loop.mute(const Mute(muted: false, generation: 2));
      speak(
        2,
        'I will read a longer sentence while you start talking over me.',
      );
    }
    if (tail >= 300 || (tail > 0 && events.transcript.contains('dog'))) {
      if (!silentAfterInterrupt ||
          !events.transcript.startsWith('the quick brown fox') ||
          !events.transcript.contains('dog')) {
        throw StateError(
          'Unexpected round trip "${events.transcript}" '
          '(interrupted: ${events.interrupted}).',
        );
      }
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Synthetic speech round trip timed out.');
});
