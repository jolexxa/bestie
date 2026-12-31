import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';

/// The native engine and all its clip storage live in a single worker arena.
class NativeAudio {
  /// Construct only in the worker, before opening any devices.
  NativeAudio(this._bindings, this._arena)
    : mixer = NativeMixer(_bindings, _arena);

  /// Load the resolved library and bind its lifetime to the engine.
  // coverage:ignore-start
  factory NativeAudio.open(String path, Arena arena) {
    final library = DynamicLibrary.open(path);
    arena.onReleaseAll(library.close);
    if (!NativeMixer.supportedBy(library.providesSymbol)) {
      throw StateError('The installed audio adapter is incomplete.');
    }
    return NativeAudio(MiniaudioBindings(library), arena);
  }
  // coverage:ignore-end

  final MiniaudioBindings _bindings;
  final Arena _arena;

  /// Sole hardware owner.
  final NativeMixer mixer;

  /// Decode a single asset in the same arena as the mixer.
  NativeClip? decode(Uint8List bytes) =>
      NativeClip.load(_bindings, _arena, bytes);
}
