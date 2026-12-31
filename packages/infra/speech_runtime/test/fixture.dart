import 'package:speech_protocol/speech_protocol.dart';

/// No real libraries or devices are used by these tests.
const libraries = SpeechLibraries(miniaudio: '', webrtc: '', nemo: '');

/// Model paths for a synthetic round trip.
const modelPaths = SpeechModels(
  asr: 'asr',
  tts: 'tts',
  codec: 'codec',
  tokenizer: 'tokens',
);

/// A live call with an independent session and generation.
const configuration = SpeechConfiguration(
  sessionId: 7,
  generation: 2,
  muted: false,
  libraries: libraries,
  models: modelPaths,
);
