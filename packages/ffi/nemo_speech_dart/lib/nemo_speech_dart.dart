/// Streaming recognition with a private NeMo Speech runtime.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:nemo_speech_dart/src/bindings.g.dart';

export 'src/bindings.g.dart';

void _validatePath(String path) {
  if (path.isEmpty || path.contains('\x00')) {
    throw ArgumentError('Expected a non-empty path without null characters.');
  }
}

/// Load NeMo and its adjacent dependencies without changing global DLL paths.
// coverage:ignore-start
DynamicLibrary openNemoLibrary(String path) {
  _validatePath(path);
  if (!Platform.isWindows) return DynamicLibrary.open(path);

  final adapter = File(path.replaceAll('/', r'\')).absolute;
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
    final getModule = kernel
        .lookupFunction<
          Int32 Function(Uint32, Pointer<Utf16>, Pointer<Pointer<Void>>),
          int Function(int, Pointer<Utf16>, Pointer<Pointer<Void>>)
        >('GetModuleHandleExW');
    const dllLoadDir = 0x100;
    const system32 = 0x800;
    return using((arena) {
      final module = load(
        adapter.path.toNativeUtf16(allocator: arena),
        nullptr,
        dllLoadDir | system32,
      );
      if (module == nullptr) throw StateError('NeMo SDK or dependency missing');
      try {
        // The ggml termination handler lives for the entire process.
        // Reloading its code between calls can abort the second open.
        const pin = 0x1;
        final base = '${adapter.parent.path}\\ggml-base.dll';
        if (getModule(
              pin,
              base.toNativeUtf16(allocator: arena),
              arena<Pointer<Void>>(),
            ) ==
            0) {
          throw StateError('Could not keep the NeMo runtime loaded.');
        }
        return DynamicLibrary.open(adapter.path);
      } finally {
        release(module);
      }
    });
  } finally {
    kernel.close();
  }
}

// coverage:ignore-end

/// A streaming recognizer owned by the caller's arena.
class SpeechRecognizer {
  /// Load a model with the supplied adapter bindings.
  SpeechRecognizer(this._api, Arena arena, {required String asr}) {
    _validatePath(asr);
    _state = using((args) {
      const capacity = 2048;
      final error = args<Char>(capacity);
      final state = _api.nemo_adapter_open_recognizer(
        asr.toNativeUtf8(allocator: args).cast(),
        error,
        capacity,
      );
      if (state == nullptr) throw StateError(error.cast<Utf8>().toDartString());
      return state;
    });
    arena.onReleaseAll(() => _api.nemo_adapter_close(_state));
  }

  /// Bind the adapter and start a dedicated recognition worker.
  // coverage:ignore-start
  factory SpeechRecognizer.open(
    String path,
    Arena arena, {
    required String asr,
  }) {
    final library = openNemoLibrary(path);
    arena.onReleaseAll(library.close);
    return SpeechRecognizer(NemoSpeechBindings(library), arena, asr: asr);
  }

  // coverage:ignore-end

  final NemoSpeechBindings _api;
  late final Pointer<Void> _state;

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
