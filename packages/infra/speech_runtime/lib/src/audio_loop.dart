import 'dart:ffi';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:speech_protocol/speech_protocol.dart' hide SpeechModels;
import 'package:speech_runtime/src/requests.dart';

const _frame = 480;
const _outputCapacity = 8192;

/// Filter one paired frame in place and report whether it remains valid.
typedef ProcessEcho =
    bool Function(
      Pointer<Float> render,
      Pointer<Float> capture,
      int delayMs,
    );

/// A single reader and writer of the paired device queues.
class AudioLoop {
  /// Allocate all transfer buffers before the first hardware callback.
  AudioLoop(
    SpeechConfiguration config,
    Arena arena,
    this._events,
    this._device,
    this._models,
    this._processEcho, {
    required bool allowHandsFree,
    Stopwatch? watchdog,
  }) : _watchdog = (watchdog ?? Stopwatch())..start(),
       _session = config.sessionId,
       _generation = config.generation,
       handsFree = allowHandsFree && _processEcho != null,
       _muted = config.muted || !allowHandsFree || _processEcho == null,
       _capture = arena<Float>(_frame),
       _render = arena<Float>(_frame),
       _source = arena<Float>(SpeechModels.samplesPerChunk),
       _output = arena<Float>(_outputCapacity);

  final int _session;
  final IsolateEventSink _events;
  final DuplexDevice _device;
  final SpeechModels _models;
  final ProcessEcho? _processEcho;
  final Pointer<Float> _capture;
  final Pointer<Float> _render;
  final Pointer<Float> _source;
  final Pointer<Float> _output;
  final Stopwatch _watchdog;
  int _lastTimestamp = -1;
  int _generation;
  bool _muted;
  int _utterance = 0;
  bool _speaking = false;
  int _loud = 0;
  double _renderEnvelope = 0;
  int _meterFrames = 0;
  _Playback? _reply;

  /// Automatic capture is safe only with a working echo filter.
  final bool handsFree;

  /// Invalidate prior capture, including pending recognizer results.
  MuteResult mute(Mute command) {
    if (command.generation <= _generation) {
      return const MuteFailed('Stale capture generation.');
    }
    _generation = command.generation;
    if (!command.muted && !handsFree) _stop();
    _setMuted(muted: command.muted);
    return const MuteApplied();
  }

  void _setMuted({required bool muted}) {
    _device.setMuted(muted: muted);
    _models.reset();
    _muted = muted;
    _speaking = false;
    _loud = 0;
    _meterFrames = 0;
  }

  /// Replace any prior output with a new, independently cancellable reply.
  SpeakResult speak(Speak command) {
    if (!handsFree && !_muted) {
      return const SpeakFailed('Finish talking before playback.');
    }
    if (command.text.trim().isEmpty) {
      return const SpeakFailed('No speech to play.');
    }
    _stop();
    final converter = _device.converter(_models.rate);
    if (!_models.speak(command.text)) {
      converter.dispose();
      return const SpeakFailed('Speech synthesis queue full.');
    }
    _reply = _Playback(command.replyId, converter);
    return const SpeechQueued();
  }

  /// Stop playback only if the requested reply is still active.
  InterruptResult interrupt(int id) {
    if (id == _reply?.id) _stop();
    return const PlaybackStopped();
  }

  void _stop() {
    final reply = _reply;
    if (reply == null) return;
    _device.flush();
    _models.cancel();
    _events.emit(PlaybackInterrupted(_session, reply.id));
    reply.converter.dispose();
    _reply = null;
  }

  /// Release any pending reply before the device and models close.
  void dispose() {
    _stop();
    _watchdog.stop();
  }

  /// Drain bounded batches, leaving time for incoming worker commands.
  void tick() {
    if (!_device.refresh()) throw StateError('Audio device disconnected.');
    final status = _device.status;
    if (status.lost_frames != 0) {
      throw StateError('Audio overrun. Reconnect to restore synchronization.');
    }
    if (_lastTimestamp != status.timestamp_ns) {
      _lastTimestamp = status.timestamp_ns;
      _watchdog.reset();
    } else if (_watchdog.elapsed > const Duration(seconds: 2)) {
      throw StateError('Audio device stopped responding.');
    }
    for (var i = 0; i < 8 && _device.read(_capture, _render, _frame); i++) {
      // Capture and reference waited in the same queue. Their common wait
      // does not add to the acoustic delay between speaker and microphone.
      if (!(_processEcho?.call(_render, _capture, status.delay_ms) ?? true)) {
        throw StateError('Echo cancellation failed.');
      }
      if (!_muted) _recognize();
    }
    for (var i = 0; i < 16 && !_muted; i++) {
      final result = _models.next();
      if (result == null) break;
      final text = result.text.trim();
      if (result.complete) {
        if (text.isNotEmpty) {
          _onset();
          _events.emit(SpeechFinal(_session, _generation, _utterance, text));
          if (!handsFree) _setMuted(muted: true);
        }
        _speaking = false;
        _loud = 0;
      } else if (text.isNotEmpty) {
        _onset();
        _events.emit(SpeechPartial(_session, _generation, _utterance, text));
      }
    }
    final reply = _reply;
    if (reply != null) _play(reply, status);
  }

  void _recognize() {
    var energy = 0.0;
    var renderEnergy = 0.0;
    for (var i = 0; i < _frame; i++) {
      final sample = _capture[i];
      energy += sample * sample;
      renderEnergy += _render[i] * _render[i];
    }
    // A slowly decaying speaker envelope covers the return path while the
    // echo filter adapts to a new device or a burst after an underrun.
    _renderEnvelope = max(sqrt(renderEnergy / _frame), _renderEnvelope * 0.95);
    final rms = sqrt(energy / _frame);
    if (++_meterFrames == 10) {
      _meterFrames = 0;
      _events.emit(MicLevel(_session, _generation, rms.clamp(0, 1)));
    }
    final threshold = max(0.012, _renderEnvelope * 0.35);
    _loud = rms >= threshold ? _loud + 1 : 0;
    if (_loud >= (_renderEnvelope > 0.03 ? 5 : 3)) _onset();
    if (!_models.feed(_capture, _frame)) {
      throw StateError('Speech recognition could not keep up.');
    }
  }

  void _onset() {
    if (_speaking) return;
    _speaking = true;
    _events.emit(SpeechOnset(_session, _generation, ++_utterance));
    _stop();
  }

  void _play(_Playback reply, bestie_ma_levels status) {
    final position = reply.firstWritePosition;
    if (!reply.started && position != null && status.position > position) {
      reply.started = true;
      _events.emit(PlaybackStarted(_session, reply.id));
    }
    if (reply.complete) {
      if (status.queued == 0) {
        _events.emit(PlaybackFinished(_session, reply.id));
        reply.converter.dispose();
        _reply = null;
      }
      return;
    }
    for (var i = 0; i < 4; i++) {
      if (reply.remaining == 0) {
        final n = _models.read(_source);
        if (n == 0) return;
        if (n == -1) {
          reply.complete = true;
          return;
        }
        reply.offset = 0;
        reply.remaining = reply.converter.convert(
          _source,
          n,
          _output,
          _outputCapacity,
        );
        if (reply.remaining < 0) throw StateError('Speech conversion failed.');
      }
      final written = _device.write(_output + reply.offset, reply.remaining);
      if (written == 0) return;
      reply
        ..firstWritePosition ??= status.position
        ..offset += written
        ..remaining -= written;
      if (reply.remaining > 0) return;
    }
  }
}

final class _Playback {
  _Playback(this.id, this.converter);
  final int id;
  final Resampler converter;
  int offset = 0;
  int remaining = 0;
  int? firstWritePosition;
  bool started = false;
  bool complete = false;
}
