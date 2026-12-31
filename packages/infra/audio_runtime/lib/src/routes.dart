import 'package:audio_protocol/audio_protocol.dart';
import 'package:clock/clock.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';

sealed class _Route {
  const _Route();
}

final class _Idle extends _Route {
  const _Idle();
}

sealed class _Running extends _Route {
  final Stopwatch _watchdog = clock.stopwatch()..start();
  int? _lastFrame;

  bool advancing(int frame) {
    if (_lastFrame != frame) {
      _lastFrame = frame;
      _watchdog.reset();
    }
    return _watchdog.elapsed < const Duration(seconds: 2);
  }
}

final class _Duplex extends _Running {
  _Duplex(this.lease);
  final int lease;
}

final class _Output extends _Running {
  Stopwatch? _draining;

  // Leave room for the last block and adjacent clips.
  bool drained({required bool audible}) {
    if (audible) {
      _draining = null;
      return false;
    }
    final elapsed = _draining ??= clock.stopwatch()..start();
    return elapsed.elapsed >= const Duration(milliseconds: 150);
  }
}

/// Serializes changes to the one physical route, preserving the engine.
final class AudioRoutes {
  /// Start without acquiring any audio hardware.
  AudioRoutes(this._mixer, this._adapterPath);

  final String _adapterPath;

  final NativeMixer _mixer;
  _Route _route = const _Idle();

  /// True only while a device needs monitoring.
  bool get running => _route is _Running;

  /// Check microphone access without prompting.
  AudioCheck check() => _mixer.device.microphoneBlocked
      ? AudioCheck.blocked
      : AudioCheck.available;

  /// Reuse an existing output or acquire the current system default.
  bool ensureOutput() {
    if (running) {
      drain(audible: true);
      return true;
    }
    if (_mixer.outputOnly() != 0) return false;
    _route = _Output();
    return true;
  }

  /// Resolve both defaults anew on every call. The initial stream is muted.
  DuplexOpenResult connect(int lease, {required bool handsFree}) {
    if (_route is _Duplex) return const DuplexFailed(AudioCheck.unavailable);
    if (check() == AudioCheck.blocked) {
      return const DuplexFailed(AudioCheck.blocked);
    }
    idle();
    final device = _mixer.device;
    final result = device.start();
    if (result != 0) {
      return DuplexFailed(
        result == DuplexDevice.accessDenied || device.microphoneBlocked
            ? AudioCheck.blocked
            : AudioCheck.unavailable,
      );
    }
    _route = _Duplex(lease);
    final token = _mixer.share(handsFree: handsFree);
    if (token == 0) {
      idle();
      return const DuplexFailed(AudioCheck.unavailable);
    }
    return DuplexOpened(
      token,
      adapterPath: _adapterPath,
      inputName: device.inputName,
      outputName: device.outputName,
    );
  }

  /// Revoke the stream before another lease can access capture.
  void disconnect(int lease) {
    if (_route case _Duplex(lease: final active) when active == lease) idle();
  }

  /// A backend may still report started when callbacks have stopped.
  bool healthy() {
    final current = _route;
    if (current is! _Running) return true;
    final device = _mixer.device;
    return device.refresh() && current.advancing(device.status.position);
  }

  /// Release output after queued audio has reached the speakers.
  void drain({required bool audible}) {
    final current = _route;
    if (current is _Output && current.drained(audible: audible)) idle();
  }

  /// Stop capture and leave paused playheads and cached clips intact.
  void idle() {
    if (!running) return;
    _mixer.idle();
    _route = const _Idle();
  }
}
