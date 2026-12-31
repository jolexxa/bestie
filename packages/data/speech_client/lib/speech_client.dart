/// Connects verified speech assets to the default audio devices.
library;

import 'package:intentions/intentions.dart';
import 'package:speech_protocol/speech_protocol.dart';

export 'package:speech_protocol/speech_protocol.dart' show SpeechModels;

@dataSource
class SpeechClient {
  SpeechClient({
    required SpeechRuntime runtime,
    required String miniaudio,
    required String webrtc,
    required String nemo,
  }) : _runtime = runtime,
       _libraries = SpeechLibraries(
         miniaudio: miniaudio,
         webrtc: webrtc,
         nemo: nemo,
       );

  final SpeechRuntime _runtime;
  final SpeechLibraries _libraries;

  Future<SpeechVerificationResult> verify(SpeechModels? models) =>
      _runtime.verify(_libraries, models);

  Stream<SpeechEvent> get events => _runtime.events;

  Future<SpeechOpenResult> open(
    SpeechModels models, {
    required int sessionId,
    required int generation,
    required bool muted,
  }) => _runtime.open(
    SpeechConfiguration(
      sessionId: sessionId,
      generation: generation,
      muted: muted,
      libraries: _libraries,
      models: models,
    ),
  );

  Future<MuteResult> setMuted({required bool muted, required int generation}) =>
      _runtime.setMuted(muted: muted, generation: generation);

  Future<SpeakResult> speak(int id, String text) => _runtime.speak(id, text);

  Future<InterruptResult> interrupt(int id) => _runtime.interrupt(id);

  Future<SpeechCloseResult> close() => _runtime.close();
}
