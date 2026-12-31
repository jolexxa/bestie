/// Streaming interfaces for a private NeMo Speech runtime.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:nemo_speech_dart/src/bindings.g.dart';

export 'src/bindings.g.dart';

/// Load NeMo and its adjacent dependencies without changing global DLL paths.
// coverage:ignore-start
DynamicLibrary openNemoLibrary(String path) {
  if (!Platform.isWindows) return DynamicLibrary.open(path);

  final kernel = DynamicLibrary.open('kernel32.dll');
  try {
    final load = kernel
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf16>, Pointer<Void>, Uint32),
          Pointer<Void> Function(Pointer<Utf16>, Pointer<Void>, int)
        >('LoadLibraryExW');
    final release = kernel
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('FreeLibrary');
    const dllLoadDir = 0x100;
    const system32 = 0x800;
    final module = using(
      (arena) => load(
        path.toNativeUtf16(allocator: arena),
        nullptr,
        dllLoadDir | system32,
      ),
    );
    if (module == nullptr) throw StateError('NeMo SDK or dependency missing');
    try {
      return DynamicLibrary.open(path);
    } finally {
      release(module);
    }
  } finally {
    kernel.close();
  }
}

// coverage:ignore-end

/// Models and independent native inference queues owned by the caller's arena.
class SpeechModels {
  /// Load model files. No native argument borrows survive initialization.
  SpeechModels(
    this._api,
    Arena arena, {
    required String asr,
    required String tts,
    required String codec,
    required String tokenizer,
    int? synthesisSeed,
  }) {
    _state = using((args) {
      const capacity = 2048;
      final error = args<Char>(capacity);
      Pointer<Char> path(String value) =>
          value.toNativeUtf8(allocator: args).cast();
      final state = _api.nemo_adapter_open(
        path(asr),
        path(tts),
        path(codec),
        path(tokenizer),
        error,
        capacity,
        synthesisSeed ?? -1,
      );
      if (state == nullptr) throw StateError(error.cast<Utf8>().toDartString());
      return state;
    });
    arena.onReleaseAll(() => _api.nemo_adapter_close(_state));
  }

  /// Bind the adapter and start independent capture and synthesis workers.
  // coverage:ignore-start
  factory SpeechModels.open(
    String path,
    Arena arena, {
    required String asr,
    required String tts,
    required String codec,
    required String tokenizer,
    int? synthesisSeed,
  }) {
    final library = openNemoLibrary(path);
    arena.onReleaseAll(library.close);
    return SpeechModels(
      NemoSpeechBindings(library),
      arena,
      asr: asr,
      tts: tts,
      codec: codec,
      tokenizer: tokenizer,
      synthesisSeed: synthesisSeed,
    );
  }

  // coverage:ignore-end

  final NemoSpeechBindings _api;
  late final Pointer<Void> _state;

  /// Synthesis sample rate in hertz.
  int get rate => _api.nemo_adapter_rate(_state);

  /// Send 48 kHz mono audio. Send zero samples to finish the stream.
  bool feed(Pointer<Float> samples, int count) =>
      _api.nemo_adapter_feed(_state, samples, count);

  /// Number of capture chunks waiting for the recognizer.
  int get pending => _api.nemo_adapter_pending(_state);

  /// Discard pending recognition and start a new stream with the next frame.
  void reset() => _api.nemo_adapter_reset(_state);

  /// Poll recognition and copy any borrowed UTF-8 before the next poll.
  Recognition? next() {
    final status = _api.nemo_adapter_next(_state);
    if (status == 0) return null;
    final text = _message;
    if (status < 0) throw StateError(text);
    return Recognition(text, complete: status == 2);
  }

  String get _message =>
      _api.nemo_adapter_message(_state).cast<Utf8>().toDartString();

  /// Enqueue a sentence for synthesis.
  bool speak(String text) => using(
    (arena) => _api.nemo_adapter_speak(
      _state,
      text.toNativeUtf8(allocator: arena).cast(),
    ),
  );

  /// Invalidate all queued synthesis and stop pending callbacks.
  void cancel() => _api.nemo_adapter_cancel(_state);

  /// Fixed capacity of the synthesis transfer buffer.
  static const samplesPerChunk = 1024;

  /// Return the number of samples copied into a [samplesPerChunk] buffer,
  /// zero while waiting and -1 after the final chunk.
  int read(Pointer<Float> samples) {
    final count = _api.nemo_adapter_read(_state, samples, samplesPerChunk);
    if (count < -1) throw StateError(_message);
    return count;
  }
}

/// A recognition hypothesis or completed utterance.
final class Recognition {
  /// Wrap a copied transcript.
  const Recognition(this.text, {required this.complete});

  /// The current text for this utterance.
  final String text;

  /// Whether the endpoint has been reached.
  final bool complete;
}
