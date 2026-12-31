import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:ptts_dart/ptts_dart.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/src/audio_loop.dart';
import 'package:webrtc_audio_processing_dart/webrtc_audio_processing_dart.dart';

/// The dynamic-library boundary, shared by live calls and headless diagnostics.
class NativeSpeech {
  /// Construct without loading any native library in the application isolate.
  const NativeSpeech();

  // Real dynamic library loading is exercised in the packaged verifier.
  // coverage:ignore-start

  /// Check both worker interfaces without loading model weights.
  void verifyAdapters(SpeechLibraries libraries) {
    _verify(openNemoLibrary(libraries.nemo), const [
      'nemo_adapter_open_recognizer',
      'nemo_adapter_feed',
      'nemo_adapter_reset',
      'nemo_adapter_next',
      'nemo_adapter_message',
      'nemo_adapter_close',
      'nemo_adapter_pending',
    ]);
    _verify(DynamicLibrary.open(libraries.ptts), const [
      'ptts_adapter_open',
      'ptts_adapter_rate',
      'ptts_adapter_speak_at_speed',
      'ptts_adapter_cancel',
      'ptts_adapter_read',
      'ptts_adapter_message',
      'ptts_adapter_close',
    ]);
  }

  void _verify(DynamicLibrary library, List<String> symbols) {
    try {
      for (final symbol in symbols) {
        if (!library.providesSymbol(symbol)) {
          throw StateError('Missing speech symbol $symbol.');
        }
      }
    } finally {
      library.close();
    }
  }

  /// Allocate isolated queues for hardware-free diagnostics.
  DuplexDevice device(String path, Arena arena, {required bool muted}) =>
      DuplexDevice.open(path, arena, muted: muted);

  /// Claim a single producer and capture reader for an active route.
  DuplexEndpoint attach(String path, Arena arena, {required int token}) =>
      DuplexDevice.attach(path, arena, token: token);

  /// Bind the processor and arrange release after the final callback.
  EchoFilter echo(String path, Arena arena) {
    final processor = EchoProcessor.open(path);
    arena.onReleaseAll(processor.dispose);
    return EchoFilter(
      processor.process,
      processor.reset,
      () => processor.voiceProbability,
    );
  }

  /// Start a recognizer independently of the selected speaking voice.
  SpeechRecognizer recognizer(SpeechConfiguration config, Arena arena) =>
      SpeechRecognizer.open(
        config.libraries.nemo,
        arena,
        asr: config.models.asr,
      );

  /// Prime the synthesis worker with the initial voice.
  SpeechSynthesizer synthesizer(SpeechConfiguration config, Arena arena) =>
      SpeechSynthesizer.open(
        config.libraries.ptts,
        arena,
        model: config.models.tts,
        voice: config.models.voice,
      );
  // coverage:ignore-end
}
