/// Connects verified speech assets to the default audio devices.
library;

import 'package:intentions/intentions.dart';
import 'package:speech_protocol/speech_protocol.dart';

@model
final class SpeechModels {
  const SpeechModels({
    required this.asr,
    required this.tts,
    required this.codec,
    required this.tokenizer,
  });

  final String asr;
  final String tts;
  final String codec;
  final String tokenizer;
}

@dataSource
class SpeechClient {
  const SpeechClient({
    required SpeechRuntime runtime,
    required this.miniaudio,
    required this.webrtc,
    required this.nemo,
  }) : _runtime = runtime;

  final SpeechRuntime _runtime;
  final String miniaudio;
  final String webrtc;
  final String nemo;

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
      miniaudio: miniaudio,
      webrtc: webrtc,
      nemo: nemo,
      asr: models.asr,
      tts: models.tts,
      codec: models.codec,
      tokenizer: models.tokenizer,
    ),
  );

  Future<MuteResult> setMuted({required bool muted, required int generation}) =>
      _runtime.setMuted(muted: muted, generation: generation);

  Future<SpeakResult> speak(int id, String text) => _runtime.speak(id, text);

  Future<InterruptResult> interrupt(int id) => _runtime.interrupt(id);

  Future<SpeechCloseResult> close() => _runtime.close();
}
