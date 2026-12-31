/// Playback and capture contracts for independent audio clients.
library;

import 'package:cancellation/cancellation.dart';

/// The mixer is usable even if individual clips could not be loaded.
enum AudioPreparationResult { ready, incomplete, unavailable }

/// Output-only access. Paths refer to local, prepared PCM WAV files.
abstract interface class ClipOutput {
  /// Cache each clip once, without requesting hardware.
  Future<AudioPreparationResult> preload(List<String> paths);

  /// Start one independent track. Cancellation applies until acceptance.
  Future<PlayResult> play(
    String path, {
    bool loop = false,
    double volume = 1,
    CancellationToken cancellation = CancellationToken.none,
  });
}

/// Outcome of requesting a track.
sealed class PlayResult {
  const PlayResult();
}

/// Playback was accepted. The handle remains valid through completion.
final class SoundStarted extends PlayResult {
  /// Return one control surface per play, even for repeated clips.
  const SoundStarted(this.playback);

  /// Independent control of this track.
  final SoundPlayback playback;
}

/// The reason a sound could not start.
enum SoundIssue {
  disabled,
  unavailable,
  missing,
  invalid,
  full,
  cancelled,
  suppressed,
}

/// No track was acquired.
final class SoundSkipped extends PlayResult {
  /// Report a recoverable playback issue.
  const SoundSkipped(this.issue);

  /// Why this request did not play.
  final SoundIssue issue;
}

/// A completed track never becomes playable again.
enum SoundCompletion { finished, stopped, failed }

/// Transport commands are scoped to a single track lifetime.
enum PlaybackControlResult { applied, invalid, ended, failed }

/// Current playback state for a clip.
enum SoundState { playing, paused, stopping, ended }

/// Full transport for one finite clip or loop.
abstract interface class SoundPlayback {
  /// Length of a single pass.
  Duration get duration;

  /// Last reported position in the current pass.
  Duration get position;

  /// Current state, including any fade to stop.
  SoundState get state;

  /// Settles exactly once, including when the output disappears.
  Future<SoundCompletion> get done;

  /// Hold the playhead.
  Future<PlaybackControlResult> pause();

  /// Continue at the current position.
  Future<PlaybackControlResult> resume();

  /// Move within a single pass, including while paused.
  Future<PlaybackControlResult> seek(Duration position);

  /// Set linear gain between zero and unity, optionally over a ramp.
  Future<PlaybackControlResult> setVolume(
    double volume, {
    Duration duration = Duration.zero,
  });

  /// Release this track, optionally after fading out.
  Future<PlaybackControlResult> stop({Duration fade = Duration.zero});
}

/// Reserve a single-use connection before asynchronous preparation.
abstract interface class DuplexPort {
  /// The adapter used for device-free queue diagnostics.
  String get adapterPath;

  /// A reservation does not start a device or access the microphone.
  DuplexLease reserve();
}

/// Known microphone access and hardware availability.
enum AudioCheck { available, blocked, unavailable }

/// A connection owns one capture reader and one stream writer.
abstract interface class DuplexLease {
  /// Non-prompting preflight before expensive preparation.
  Future<AudioCheck> check();

  /// Start muted. Half-duplex sessions exclude playback while listening.
  Future<DuplexOpenResult> open({required bool handsFree});

  /// Revoke pending activation immediately, then await hardware release.
  Future<void> close();
}

/// Result of activating a reserved connection.
sealed class DuplexOpenResult {
  const DuplexOpenResult();
}

/// A one-use token for attaching the producer in its own worker.
final class DuplexOpened extends DuplexOpenResult {
  /// Route labels are optional when the host does not supply them.
  const DuplexOpened(
    this.token, {
    required this.adapterPath,
    this.inputName,
    this.outputName,
  });

  /// Tokens can only be claimed in the library instance that issued them.
  final String adapterPath;

  /// Opaque endpoint identifier scoped to the lifetime of the lease.
  final int token;

  /// Active capture device.
  final String? inputName;

  /// Active output device.
  final String? outputName;
}

/// The connection could not be activated.
final class DuplexFailed extends DuplexOpenResult {
  /// Report denial separately from device loss.
  const DuplexFailed(this.reason);

  /// Why activation failed.
  final AudioCheck reason;
}
