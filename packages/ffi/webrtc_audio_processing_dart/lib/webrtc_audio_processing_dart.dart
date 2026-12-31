/// Processing for 10 ms, 48 kHz mono render and capture frames.
library;

import 'dart:ffi';

import 'package:webrtc_audio_processing_dart/src/bindings.g.dart';

final class EchoProcessor {
  factory EchoProcessor.open(String path) {
    final library = DynamicLibrary.open(path);
    return EchoProcessor.bind(EchoBindings(library), library.close);
  }

  /// Takes ownership of a loaded module, including on initialization failure.
  factory EchoProcessor.bind(EchoBindings api, void Function() unload) {
    try {
      final handle = api.bestie_apm_create();
      if (handle == nullptr) throw StateError('AEC3 initialization failed');
      return EchoProcessor._(api, handle, unload);
    } on Object {
      unload();
      rethrow;
    }
  }

  EchoProcessor._(this._api, this._handle, this._unload);

  final void Function() _unload;
  final EchoBindings _api;
  Pointer<BestieApm> _handle;

  /// Borrows 480 samples per plane. On success, replaces capture in place.
  bool process(Pointer<Float> render, Pointer<Float> capture, int delayMs) =>
      _handle != nullptr &&
      _api.bestie_apm_process(_handle, render, capture, delayMs) == 0;

  bool reset() => _handle != nullptr && _api.bestie_apm_reset(_handle) == 0;

  void dispose() {
    if (_handle == nullptr) return;
    final handle = _handle;
    _handle = nullptr;
    try {
      _api.bestie_apm_destroy(handle);
    } finally {
      _unload();
    }
  }
}
