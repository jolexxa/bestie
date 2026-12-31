import 'package:ffi/ffi.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:speech_protocol/speech_protocol.dart' hide SpeechModels;
import 'package:speech_runtime/src/audio_loop.dart';
import 'package:webrtc_audio_processing_dart/webrtc_audio_processing_dart.dart';

/// An arena-owned echo filter that can be reset between acoustic paths.
final class EchoFilter {
  /// Borrow the processor's operations for the life of the session.
  const EchoFilter(this.process, this.reset);

  /// Clean a frame using the corresponding speaker waveform.
  final ProcessEcho process;

  /// Forget the previous acoustic path.
  final bool Function() reset;
}

/// The dynamic-library boundary, shared by live calls and headless diagnostics.
class NativeSpeech {
  /// Construct without loading any native library in the application isolate.
  const NativeSpeech();

  // Real dynamic library loading is exercised in the packaged verifier.
  // coverage:ignore-start

  /// Validate the speech adapter without acquiring model weights.
  void verifyAdapter(String path) {
    final library = openNemoLibrary(path);
    try {
      for (final symbol in const [
        'nemo_adapter_open',
        'nemo_adapter_rate',
        'nemo_adapter_feed',
        'nemo_adapter_reset',
        'nemo_adapter_next',
        'nemo_adapter_pending',
        'nemo_adapter_message',
        'nemo_adapter_speak',
        'nemo_adapter_cancel',
        'nemo_adapter_read',
        'nemo_adapter_close',
      ]) {
        if (!library.providesSymbol(symbol)) {
          throw StateError('Missing NeMo symbol $symbol.');
        }
      }
    } finally {
      library.close();
    }
  }

  /// Allocate queues only. Hardware startup is always a separate step.
  DuplexDevice device(String path, Arena arena, {required bool muted}) =>
      DuplexDevice.open(path, arena, muted: muted);

  /// Bind the processor and arrange release after the final callback.
  EchoFilter echo(String path, Arena arena) {
    final processor = EchoProcessor.open(path);
    arena.onReleaseAll(processor.dispose);
    return EchoFilter(processor.process, processor.reset);
  }

  /// Load the speech pack into the two inference threads.
  SpeechModels models(
    SpeechConfiguration config,
    Arena arena, {
    int? synthesisSeed,
  }) => SpeechModels.open(
    config.libraries.nemo,
    arena,
    asr: config.models.asr,
    tts: config.models.tts,
    codec: config.models.codec,
    tokenizer: config.models.tokenizer,
    synthesisSeed: synthesisSeed,
  );
  // coverage:ignore-end
}
