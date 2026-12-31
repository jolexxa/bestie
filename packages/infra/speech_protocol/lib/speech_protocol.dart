/// Local duplex speech independent of agent and audio device implementations.
library;

abstract interface class SpeechRuntime {
  Stream<SpeechEvent> get events;
  Future<SpeechVerificationResult> verify(
    SpeechLibraries libraries,
    SpeechModels? models,
  );
  Future<SpeechOpenResult> open(SpeechConfiguration configuration);
  Future<MuteResult> setMuted({required bool muted, required int generation});
  Future<SpeakResult> speak(
    int replyId,
    String text, {
    required SpeechOutput output,
  });
  Future<InterruptResult> interrupt(int replyId);
  Future<SpeechCloseResult> close();
}

final class SpeechLibraries {
  const SpeechLibraries({
    required this.webrtc,
    required this.nemo,
    required this.ptts,
  });

  final String webrtc;
  final String nemo;
  final String ptts;
}

/// Settings captured once when a reply starts rendering, shared by all its
/// sentences including any rendered ahead of playback.
final class SpeechOutput {
  const SpeechOutput({required this.voice, this.speed = normalSpeed});

  static const double minimumSpeed = 0.75;
  static const double normalSpeed = 1;
  static const double maximumSpeed = 2;

  final String voice;
  final double speed;
}

final class SpeechModels {
  const SpeechModels({
    required this.asr,
    required this.tts,
    required this.voice,
  });

  final String asr;
  final String tts;
  final String voice;
}

final class SpeechConfiguration {
  const SpeechConfiguration({
    required this.sessionId,
    required this.generation,
    required this.muted,
    required this.libraries,
    required this.models,
  });

  final int sessionId;
  final int generation;
  final bool muted;
  final SpeechLibraries libraries;
  final SpeechModels models;
}

sealed class SpeechEvent {
  const SpeechEvent(this.sessionId);
  final int sessionId;
}

sealed class CaptureEvent extends SpeechEvent {
  const CaptureEvent(super.sessionId, this.generation);
  final int generation;
}

final class MicLevel extends CaptureEvent {
  const MicLevel(super.sessionId, super.generation, this.level);

  /// Normalized amplitude in [0, 1].
  final double level;
}

/// A gap invalidated the unfinished utterance. The connection remains open.
final class CaptureInterrupted extends CaptureEvent {
  const CaptureInterrupted(
    super.sessionId,
    super.generation,
    this.throughUtterance,
  );

  /// Ignore any delayed transcript at or before this utterance.
  final int throughUtterance;
}

/// Capture has caught up and a fresh utterance can begin.
final class CaptureResumed extends CaptureEvent {
  const CaptureResumed(super.sessionId, super.generation);
}

sealed class UtteranceEvent extends CaptureEvent {
  const UtteranceEvent(super.sessionId, super.generation, this.utteranceId);

  /// Monotonically increasing within a capture generation.
  final int utteranceId;
}

/// Possible speech. No word has been recognized yet.
final class SpeechOnset extends UtteranceEvent {
  const SpeechOnset(super.sessionId, super.generation, super.utteranceId);
}

/// The first word of an utterance, immediately before its partial or final.
final class SpeechConfirmed extends UtteranceEvent {
  const SpeechConfirmed(super.sessionId, super.generation, super.utteranceId);
}

/// Recognition has fallen behind real time by at least a second.
final class SpeechDelayed extends UtteranceEvent {
  const SpeechDelayed(super.sessionId, super.generation, super.utteranceId);
}

/// Buffered speech is being processed, but no new words are available yet.
final class SpeechProgress extends UtteranceEvent {
  const SpeechProgress(super.sessionId, super.generation, super.utteranceId);
}

final class SpeechPartial extends UtteranceEvent {
  const SpeechPartial(
    super.sessionId,
    super.generation,
    super.utteranceId,
    this.text,
  );
  final String text;
}

final class SpeechFinal extends UtteranceEvent {
  const SpeechFinal(
    super.sessionId,
    super.generation,
    super.utteranceId,
    this.text,
  );
  final String text;
}

sealed class PlaybackEvent extends SpeechEvent {
  const PlaybackEvent(super.sessionId, this.replyId);
  final int replyId;
}

final class PlaybackStarted extends PlaybackEvent {
  const PlaybackStarted(super.sessionId, super.replyId);
}

final class PlaybackFinished extends PlaybackEvent {
  const PlaybackFinished(super.sessionId, super.replyId);
}

final class PlaybackInterrupted extends PlaybackEvent {
  const PlaybackInterrupted(super.sessionId, super.replyId);
}

final class SpeechUnavailable extends SpeechEvent {
  const SpeechUnavailable(super.sessionId, this.reason);
  final String reason;
}

sealed class SpeechVerificationResult {
  const SpeechVerificationResult();
}

final class SpeechVerified extends SpeechVerificationResult {
  const SpeechVerified();
}

final class SpeechVerificationFailed extends SpeechVerificationResult {
  const SpeechVerificationFailed(this.reason);
  final String reason;
}

sealed class SpeechOpenResult {
  const SpeechOpenResult();
}

final class SpeechOpened extends SpeechOpenResult {
  const SpeechOpened({this.handsFree = true, this.inputName, this.outputName});

  /// When false, capture must stay muted until explicitly requested.
  final bool handsFree;

  /// Capture endpoint at startup, when identified by the audio backend.
  final String? inputName;

  /// Playback endpoint at startup, when identified by the audio backend.
  final String? outputName;
}

final class SpeechOpenFailed extends SpeechOpenResult {
  const SpeechOpenFailed(this.reason);
  final String reason;
}

/// The host explicitly restricted or refused microphone access.
final class MicrophoneBlocked extends SpeechOpenFailed {
  const MicrophoneBlocked()
    : super(
        'Mic blocked. Allow microphone access for your terminal or editor.',
      );
}

sealed class MuteResult {
  const MuteResult();
}

final class MuteApplied extends MuteResult {
  const MuteApplied();
}

final class MuteFailed extends MuteResult {
  const MuteFailed(this.reason);
  final String reason;
}

sealed class SpeakResult {
  const SpeakResult();
}

final class SpeechQueued extends SpeakResult {
  const SpeechQueued();
}

final class SpeakFailed extends SpeakResult {
  const SpeakFailed(this.reason);
  final String reason;
}

sealed class InterruptResult {
  const InterruptResult();
}

final class PlaybackStopped extends InterruptResult {
  const PlaybackStopped();
}

final class InterruptFailed extends InterruptResult {
  const InterruptFailed(this.reason);
  final String reason;
}

sealed class SpeechCloseResult {
  const SpeechCloseResult();
}

final class SpeechClosed extends SpeechCloseResult {
  const SpeechClosed();
}

final class SpeechCloseFailed extends SpeechCloseResult {
  const SpeechCloseFailed(this.reason);
  final String reason;
}
