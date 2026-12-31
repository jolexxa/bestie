import 'package:speech_protocol/speech_protocol.dart';

/// No real libraries or devices are used by these tests.
const libraries = SpeechLibraries(
  webrtc: '',
  nemo: '',
  ptts: '',
);

/// Model paths for a synthetic round trip.
const tilly = SpeechOutput(voice: 'tilly');

const modelPaths = SpeechModels(
  asr: 'asr',
  tts: 'tts',
  voice: 'tilly',
);

/// A live call with an independent session and generation.
const configuration = SpeechConfiguration(
  sessionId: 7,
  generation: 2,
  muted: false,
  libraries: libraries,
  models: modelPaths,
);
