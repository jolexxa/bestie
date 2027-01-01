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
  native.verifyAdapters(request.libraries);
  _verifyEcho(request, native);
  if (request.models case final models?) {
    await _roundTrip(
      request.adapterPath,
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

void _verifyEcho(Verify request, NativeSpeech native) {
  using((arena) {
    final device = native.device(request.adapterPath, arena, muted: true);
    final processor = native.echo(request.libraries.webrtc, arena);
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

const _question =
    'The quick brown fox jumps over the lazy dog. What did the fox jump over?';

enum _Phase {
  recording,
  settling,
  waiting,
  playing,
  overlapping,
  interrupted,
  answering,
  complete,
}

/// Count simulated audio time separately from waits for recognition.
final class _Progress {
  static const _limit = 12000;
  _Phase _phase = _Phase.recording;
  int _frames = 0;
  int _pending = 0;
  int _waiting = 0;

  bool ready(_Phase phase, int pending) {
    if (pending > 64) {
      if (pending < _pending) _waiting = 0;
      _pending = pending;
      _check(phase, ++_waiting);
      return false;
    }
    _waiting = 0;
    if (phase != _phase) _frames = 0;
    _phase = phase;
    _check(phase, ++_frames);
    return true;
  }

  void _check(_Phase phase, int ticks) {
    if (ticks <= _limit) return;
    throw StateError(
      'Synthetic speech round trip timed out while ${phase.name}.',
    );
  }
}

final class _FixtureEvents implements IsolateEventSink {
  _Phase phase = _Phase.recording;
  String transcript = '';

  @override
  void emit(Object? event) {
    switch (event) {
      case PlaybackFinished(replyId: 1):
        phase = _Phase.settling;
      case PlaybackStarted(replyId: 2):
        phase = _Phase.playing;
      case PlaybackInterrupted(replyId: 2) when phase == _Phase.overlapping:
        phase = _Phase.interrupted;
      case PlaybackFinished(replyId: 3):
        phase = _Phase.complete;
      case SpeechConfirmed()
          when phase != _Phase.overlapping && phase != _Phase.interrupted:
        throw StateError(
          'Playback caused a self-interruption while '
          '${phase.name}.',
        );
      case SpeechFinal(:final text):
        transcript = '$transcript $text'.trim();
    }
  }
}

String _words(String text) =>
    text.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

/// A predictable answer keeps the audio check independent of model providers.
String _answer(_FixtureEvents events) {
  if (events.phase != _Phase.interrupted ||
      _words(events.transcript) != _words(_question)) {
    throw StateError(
      'Unexpected round trip "${events.transcript}" '
      'while ${events.phase.name}.',
    );
  }
  return 'The fox jumped over the lazy dog.';
}

Future<void> _roundTrip(
  String adapterPath,
  SpeechConfiguration config,
  NativeSpeech native,
) => using((arena) async {
  final recognizer = native.recognizer(config, arena);
  final synthesizer = native.synthesizer(config, arena);
  final filter = native.echo(config.libraries.webrtc, arena);
  final echo = EchoPolicy.filteredHandsFree(
    EchoFilter(
      (render, capture, _) => filter.process(render, capture, 40),
      filter.reset,
      filter.voiceProbability,
    ),
  );
  final device = native.device(
    adapterPath,
    arena,
    muted: echo.startsMuted(config),
  );
  final events = _FixtureEvents();
  final loop = AudioLoop(
    config,
    arena,
    events,
    device,
    recognizer,
    synthesizer,
    echo,
    watchdog: Stopwatch(),
  );
  arena.onReleaseAll(loop.dispose);
  const capacity = 1500;
  final recorded = arena<Float>(_frame * capacity);
  final input = arena<Float>(_frame);
  final output = arena<Float>(_frame);
  final room = _Room();
  final progress = _Progress();
  var previousSilence = 0;

  void speak(int id, String text) {
    final result = loop.speak(
      Speak(id, text, output: SpeechOutput(voice: config.models.voice)),
    );
    if (result is SpeakFailed) throw StateError(result.reason);
  }

  Future<int> transfer([Pointer<Float>? near]) async {
    // Stretch only the synthetic clock under CPU contention. The live
    // callback never waits for the recognizer.
    do {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    } while (!progress.ready(events.phase, recognizer.pending));
    room.microphone(input, near: near, speakerGain: 0.5);
    if (!device.transfer(input, output, _frame)) {
      throw StateError('Synthetic duplex transfer failed.');
    }
    if (events.phase == _Phase.interrupted && _energy(output) != 0) {
      throw StateError('Late output after interruption.');
    }
    room.speakers(output);
    loop.tick();
    final silence = device.status.silence_frames;
    final played = _frame - (silence - previousSilence);
    previousSilence = silence;
    return played;
  }

  // Record through the real playback queue with the microphone muted.
  speak(1, _question);
  var samples = 0;
  while (events.phase == _Phase.recording) {
    final played = await transfer();
    if (samples + played + _frame > capacity * _frame) {
      throw StateError('Recording buffer full.');
    }
    // Discard only the callback's underrun padding.
    recorded
        .asTypedList(_frame * capacity)
        .setRange(samples, samples + played, output.asTypedList(_frame));
    samples += played;
  }
  final voice = recorded.asTypedList(samples);
  if (voice.isNotEmpty) {
    final rms = sqrt(voice.fold<double>(0, (sum, x) => sum + x * x) / samples);
    final gain = (0.1 / rms).clamp(0.5, 3.0);
    for (var i = 0; i < samples; i++) {
      voice[i] = (voice[i] * gain).clamp(-0.9, 0.9);
    }
  }
  for (var i = 0; i < 60; i++) {
    await transfer();
  }

  // Interrupt 1.5 seconds into audible playback with a -20 dBFS talker.
  loop.mute(const Mute(muted: false, generation: 2));
  events.phase = _Phase.waiting;
  // Both talkers use the same voice. This line leaves the first two words
  // of the question audible through echo cancellation during the overlap.
  speak(
    2,
    'I have the latest test results and I can go through each one '
    'while you take a look at the changes.',
  );
  var playback = 0;
  while (playback < 150 * _frame) {
    final played = await transfer();
    if (events.phase == _Phase.playing) playback += played;
  }
  events.phase = _Phase.overlapping;
  for (var offset = 0; offset < samples; offset += _frame) {
    await transfer(recorded + offset);
  }
  for (var i = 0; i < 300; i++) {
    await transfer();
    if (_words(events.transcript) == _words(_question)) break;
  }

  final answer = _answer(events);
  events.phase = _Phase.answering;
  speak(3, answer);
  var audible = 0;
  while (events.phase != _Phase.complete) {
    await transfer();
    if (_energy(output) >= 0.0001 * _frame) audible++;
  }
  // Require 100 ms above -40 dBFS at the speaker, after resampling.
  if (audible < 10) throw StateError('No audible answer to the question.');
});
