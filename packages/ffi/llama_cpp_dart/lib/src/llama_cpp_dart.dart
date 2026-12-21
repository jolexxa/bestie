import 'dart:ffi';
import 'dart:io';

import 'package:llama_cpp_dart/src/bindings/llama_cpp_bindings.dart';

/// One llama.cpp dynamic library and the generated bindings over it.
///
/// Open the runtime, common and multimodal libraries separately.
class LlamaCpp {
  /// Opens the dynamic library at [libraryPath].
  factory LlamaCpp.open({required String libraryPath}) =>
      LlamaCpp._(DynamicLibrary.open(libraryPath));

  LlamaCpp._(this.dylib) : bindings = LlamaCppBindings(dylib);

  /// The open dynamic library handle.
  final DynamicLibrary dylib;

  /// Generated FFI bindings.
  final LlamaCppBindings bindings;

  /// The runtime library's file name, defaulting to the host platform.
  static String defaultLibraryFileName({String? operatingSystem}) =>
      _libraryFileName('llama', operatingSystem);

  /// The library that exports the model memory predictor.
  static String defaultCommonLibraryFileName({String? operatingSystem}) =>
      _libraryFileName('llama-common', operatingSystem);

  /// The library that exports the projector memory predictor.
  static String defaultMtmdLibraryFileName({String? operatingSystem}) =>
      _libraryFileName('mtmd', operatingSystem);

  static String _libraryFileName(String name, String? operatingSystem) =>
      switch (operatingSystem ?? Platform.operatingSystem) {
        'macos' => 'lib$name.dylib',
        'linux' => 'lib$name.so',
        'windows' => '$name.dll',
        final other => throw UnsupportedError('Unsupported platform: $other'),
      };
}
