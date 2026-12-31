/// Local, streaming text to speech on the CPU.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:ptts_dart/src/bindings.g.dart';

export 'src/bindings.g.dart';

bool _valid(String value) => value.isNotEmpty && !value.contains('\x00');

/// One Phonon model and its cancellable synthesis worker.
class SpeechSynthesizer {
  SpeechSynthesizer(
    this._api,
    Arena arena, {
    required String model,
    required String voice,
  }) {
    if (!_valid(model) || !_valid(voice)) {
      throw ArgumentError('Expected non-empty paths without null characters.');
    }
    _state = using((args) {
      const capacity = 2048;
      final error = args<Char>(capacity);
      final state = _api.ptts_adapter_open(
        model.toNativeUtf8(allocator: args).cast(),
        voice.toNativeUtf8(allocator: args).cast(),
        error,
        capacity,
      );
      if (state == nullptr) throw StateError(error.cast<Utf8>().toDartString());
      return state;
    });
    arena.onReleaseAll(() => _api.ptts_adapter_close(_state));
  }

  // coverage:ignore-start
  factory SpeechSynthesizer.open(
    String path,
    Arena arena, {
    required String model,
    required String voice,
  }) {
    final library = DynamicLibrary.open(path);
    arena.onReleaseAll(library.close);
    return SpeechSynthesizer(
      PttsBindings(library),
      arena,
      model: model,
      voice: voice,
    );
  }
  // coverage:ignore-end

  static const samplesPerChunk = 1024;

  final PttsBindings _api;
  late final Pointer<Void> _state;

  int get rate => _api.ptts_adapter_rate(_state);

  /// Queue a sentence at its own voice and pitch-preserving speed.
  bool speak(String text, {required String voice, required double speed}) {
    if (!_valid(text) || !_valid(voice)) return false;
    return using(
      (args) => _api.ptts_adapter_speak_at_speed(
        _state,
        text.toNativeUtf8(allocator: args).cast(),
        voice.toNativeUtf8(allocator: args).cast(),
        speed,
      ),
    );
  }

  /// Discard any queued sentences and unread audio.
  void cancel() => _api.ptts_adapter_cancel(_state);

  /// Copy up to [samplesPerChunk] samples. Zero means waiting, -1 finished.
  int read(Pointer<Float> samples) {
    final count = _api.ptts_adapter_read(_state, samples, samplesPerChunk);
    if (count < -1) {
      throw StateError(
        _api.ptts_adapter_message(_state).cast<Utf8>().toDartString(),
      );
    }
    return count;
  }
}
