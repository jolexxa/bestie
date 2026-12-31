import 'dart:collection';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:ptts_dart/ptts_dart.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/src/requests.dart';
import 'package:speech_runtime/src/synthesis_script.dart';

part 'capture.dart';
part 'echo_policy.dart';
part 'playback.dart';
part 'recognition_input.dart';

const _frame = 480;

/// Capture and playback advance independently on the same device clock.
class AudioLoop {
  /// Allocate all transfer buffers before the first hardware callback.
  AudioLoop(
    SpeechConfiguration config,
    Arena arena,
    IsolateEventSink events,
    DuplexDevice device,
    SpeechRecognizer recognizer,
    SpeechSynthesizer synthesizer,
    EchoPolicy echo, {
    required Stopwatch watchdog,
  }) : _monitor = _DeviceMonitor(device, watchdog),
       _playback = _Playback(
         config.sessionId,
         arena,
         events,
         device,
         synthesizer,
       ) {
    _capture = _Capture(
      config,
      arena,
      events,
      device,
      recognizer,
      echo,
      interrupt: _playback.stop,
    );
  }

  final _DeviceMonitor _monitor;
  final _Playback _playback;
  late final _Capture _capture;

  /// Automatic capture is safe only with a working echo filter.
  bool get handsFree => _capture.echo.handsFree;

  /// Request the default device only for a live call.
  SpeechOpenResult start() => _monitor.start(handsFree: handsFree);

  /// Invalidate prior capture, including pending recognizer results.
  MuteResult mute(Mute command) => _capture.mute(command);

  /// Replace any prior output with a new, independently cancellable reply.
  SpeakResult speak(Speak command) {
    if (!_capture.allowsPlayback) {
      return const SpeakFailed('Finish talking before playback.');
    }
    return _playback.speak(command);
  }

  /// Stop playback only if the requested reply is still active.
  InterruptResult interrupt(int id) {
    _playback.stop(id);
    return const PlaybackStopped();
  }

  /// Release any pending reply before the device and models close.
  void dispose() {
    _playback.stop();
    _monitor.dispose();
  }

  /// Drain bounded batches, leaving time for incoming worker commands.
  void tick() {
    final status = _monitor.refresh();
    _capture.tick(status, replying: _playback.active);
    _playback.tick(status);
  }
}

final class _DeviceMonitor {
  _DeviceMonitor(this._device, this._watchdog) {
    _watchdog.start();
  }

  final DuplexDevice _device;
  final Stopwatch _watchdog;
  int? _lastTimestamp;

  SpeechOpenResult start({required bool handsFree}) {
    const denied = SpeechOpenFailed(
      'Mic blocked. Allow microphone access for your terminal or editor.',
    );
    if (_device.microphoneBlocked) return denied;
    final error = _device.start();
    return switch (error) {
      0 => SpeechOpened(
        handsFree: handsFree,
        inputName: _device.inputName,
        outputName: _device.outputName,
      ),
      DuplexDevice.accessDenied => denied,
      _ => SpeechOpenFailed(
        'Could not start audio ($error). '
        'Check your microphone permission and devices.',
      ),
    };
  }

  bestie_ma_levels refresh() {
    if (!_device.refresh()) throw StateError('Audio device disconnected.');
    final status = _device.status;
    if (_lastTimestamp != status.timestamp_ns) {
      _lastTimestamp = status.timestamp_ns;
      _watchdog.reset();
    } else if (_watchdog.elapsed > const Duration(seconds: 2)) {
      throw StateError('Audio device stopped responding.');
    }
    return status;
  }

  void dispose() => _watchdog.stop();
}
