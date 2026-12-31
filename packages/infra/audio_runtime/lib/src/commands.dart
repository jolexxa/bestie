import 'package:audio_protocol/audio_protocol.dart';

/// Worker requests contain only descriptions of work, never sample data.
sealed class AudioCommand<T extends Object> {
  const AudioCommand();

  /// Outcome if the worker is unavailable.
  T get failure;
}

/// Construct the engine without acquiring hardware.
final class Initialize extends AudioCommand<AudioPreparationResult> {
  /// Use the resolved native library.
  const Initialize(this.library);

  /// Absolute library path.
  final String library;

  @override
  AudioPreparationResult get failure => AudioPreparationResult.unavailable;
}

/// Cache each valid file independently.
final class Preload extends AudioCommand<AudioPreparationResult> {
  /// Paths are resolved by the caller.
  const Preload(this.paths);

  /// Local, immutable WAV assets.
  final List<String> paths;

  @override
  AudioPreparationResult get failure => AudioPreparationResult.unavailable;
}

/// Result of preparing a path and route before committing a play.
sealed class OutputReadiness {
  const OutputReadiness();
}

/// The worker has a decoded clip and an available route.
final class OutputReady extends OutputReadiness {
  /// No playhead has been allocated yet.
  const OutputReady();
}

/// Prime any slow file or device work before the caller commits the play.
final class PrepareOutput extends AudioCommand<OutputReadiness> {
  /// Only prepare the output for this request.
  const PrepareOutput(this.request);

  /// Expected clip and gain.
  final Play request;

  @override
  Rejected get failure => request.failure;
}

/// A worker-local track can be addressed by id only within its connection.
sealed class PlayReceipt {
  const PlayReceipt();
}

/// One playhead, independent of all other plays of the same clip.
final class Accepted extends PlayReceipt {
  /// Report the duration of one pass.
  const Accepted(this.id, this.duration);

  /// Track identifier in this worker.
  final int id;

  /// Length of one pass.
  final Duration duration;
}

/// Recoverable failure to start playback.
final class Rejected extends PlayReceipt implements OutputReadiness {
  /// No track was allocated.
  const Rejected(this.issue);

  /// Reason for skipping the clip.
  final SoundIssue issue;
}

/// Start a clip with a fresh playhead.
final class Play extends AudioCommand<PlayReceipt> {
  /// Loop until stopped when [loop] is true.
  const Play(this.path, {required this.loop, required this.volume});

  /// Local file to play.
  final String path;

  /// Whether to repeat the clip.
  final bool loop;

  /// Initial linear gain.
  final double volume;

  @override
  Rejected get failure => const Rejected(SoundIssue.unavailable);
}

/// Address a single playhead.
sealed class Control extends AudioCommand<PlaybackControlResult> {
  const Control(this.id);

  /// Track identifier in this worker.
  final int id;

  @override
  PlaybackControlResult get failure => PlaybackControlResult.failed;
}

/// Hold the current position.
final class Pause extends Control {
  /// Pause one active track.
  const Pause(super.id);
}

/// Continue from a held position.
final class Resume extends Control {
  /// Resume one paused track.
  const Resume(super.id);
}

/// Move the cursor within one pass.
final class Seek extends Control {
  /// Seek a playing or paused track.
  const Seek(super.id, this.position);

  /// New position relative to the start.
  final Duration position;
}

/// Change a track's gain without affecting other sources.
final class Gain extends Control {
  /// Set or ramp to [volume].
  const Gain(super.id, this.volume, this.duration);

  /// Target linear gain.
  final double volume;

  /// Ramp length.
  final Duration duration;
}

/// Retire one playhead.
final class Stop extends Control {
  /// Stop immediately when the fade is zero.
  const Stop(super.id, this.fade);

  /// Time to fade out.
  final Duration fade;
}

/// Notifications sent independently of command responses.
sealed class AudioEvent {
  const AudioEvent();
}

/// The engine has released its hardware after an unexpected failure.
final class EngineLost extends AudioEvent {
  /// All handles associated with the previous engine are invalid.
  const EngineLost();
}

/// Worker progress carries transport state only.
sealed class TrackEvent extends AudioEvent {
  const TrackEvent(this.id, this.position);

  /// Worker-local track id.
  final int id;

  /// Position in the current pass.
  final Duration position;
}

/// The cursor or transport has changed.
final class Progress extends TrackEvent {
  /// The track is still live.
  const Progress(super.id, super.position, this.state);

  /// Current transport state.
  final SoundState state;
}

/// Final event for a track.
final class Finished extends TrackEvent {
  /// The playhead has been retired.
  const Finished(super.id, super.position, this.completion);

  /// Reason playback ended.
  final SoundCompletion completion;
}

/// Query capture access without opening the device.
final class Check extends AudioCommand<AudioCheck> {
  /// Run a non-prompting preflight.
  const Check();

  @override
  AudioCheck get failure => AudioCheck.unavailable;
}

/// Acquire the current default input and output devices.
final class Connect extends AudioCommand<DuplexOpenResult> {
  /// A lease may activate once.
  const Connect(this.lease, {required this.handsFree});

  /// Connection identity for matching release.
  final int lease;

  /// Whether the stream supplies echo cancellation.
  final bool handsFree;

  @override
  DuplexFailed get failure => const DuplexFailed(AudioCheck.unavailable);
}

/// Releasing either a route or the engine requires an acknowledgement.
sealed class Release extends AudioCommand<bool> {
  const Release();

  @override
  bool get failure => false;
}

/// Revoke just this duplex stream.
final class Disconnect extends Release {
  /// A late close cannot disconnect another lease.
  const Disconnect(this.lease);

  /// Connection identity.
  final int lease;
}

/// Stop callbacks before disposing of any native resources.
final class Shutdown extends Release {
  /// End this engine's lifetime.
  const Shutdown();
}
