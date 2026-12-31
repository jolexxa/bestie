import 'package:speech_protocol/speech_protocol.dart';

/// A worker command and its corresponding result type.
sealed class SpeechRequest<T extends Object> {
  /// Create an immutable command.
  const SpeechRequest();

  /// Convert a transport failure into the operation’s failure type.
  T failed(String message);
}

/// Load the models and start a single duplex session.
final class Open extends SpeechRequest<SpeechOpenResult> {
  /// Use the specified device and model paths.
  const Open(this.configuration);

  /// Resolved paths and initial capture state.
  final SpeechConfiguration configuration;

  @override
  SpeechOpenFailed failed(String message) => SpeechOpenFailed(message);
}

/// Replace the current capture generation.
final class Mute extends SpeechRequest<MuteResult> {
  /// Control whether the next generation records speech.
  const Mute({required this.muted, required this.generation});

  /// Whether the microphone is silenced.
  final bool muted;

  /// Monotonically increasing capture identifier.
  final int generation;

  @override
  MuteFailed failed(String message) => MuteFailed(message);
}

/// Synthesize one reply.
final class Speak extends SpeechRequest<SpeakResult> {
  /// Associate rendered audio with a reply identifier.
  const Speak(this.replyId, this.text, {required this.voice});

  /// Identifier of the affected reply.
  final int replyId;

  /// Text ready for synthesis.
  final String text;

  /// Voice file used throughout this reply, including prefetched sentences.
  final String voice;

  @override
  SpeakFailed failed(String message) => SpeakFailed(message);
}

/// Cancel output for a specific reply.
final class Interrupt extends SpeechRequest<InterruptResult> {
  /// Do nothing if a newer reply has started.
  const Interrupt(this.replyId);

  /// Identifier of the affected reply.
  final int replyId;

  @override
  InterruptFailed failed(String message) => InterruptFailed(message);
}

/// Release native resources on the worker isolate.
final class Close extends SpeechRequest<SpeechCloseResult> {
  /// End the current call.
  const Close();

  @override
  SpeechCloseFailed failed(String message) => SpeechCloseFailed(message);
}

/// Exercise the same queues and models without any hardware I/O.
final class Verify extends SpeechRequest<SpeechVerificationResult> {
  /// Run a synthetic duplex call and optionally a model round trip.
  const Verify(this.libraries, this.models);

  /// Absolute library paths used for both tests.
  final SpeechLibraries libraries;

  /// A complete pack enables the speech round trip.
  final SpeechModels? models;

  @override
  SpeechVerificationFailed failed(String message) =>
      SpeechVerificationFailed(message);
}
