import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:webrtc_audio_processing_dart/webrtc_audio_processing_dart.dart';

import 'helpers.dart';
import 'speech_build.dart';

const _package = 'packages/ffi/webrtc_audio_processing_dart';
const _bridge = '$_package/webrtc_apm_bridge';

Future<void> stageWebRtcAssets(String os, String arch, Set<String> hits) async {
  final name = switch (os) {
    'windows' => 'bestie_webrtc_apm.dll',
    'macos' => 'libbestie_webrtc_apm.dylib',
    _ => 'libbestie_webrtc_apm.so',
  };
  final dir = Directory('$_package/assets/native/$os/$arch');
  final library = File(p.join(dir.path, name));
  if (reuseSpeechBinary(hits, 'webrtc', () => _check(library))) return;
  final cargo = cargoTargetDir(Directory.current.path);
  await runSpeechBuild('cargo', [
    'build',
    '--locked',
    '--release',
    '--manifest-path',
    '$_bridge/Cargo.toml',
    '--target-dir',
    cargo,
  ]);
  final file = File(p.join(cargo, 'release', name));
  await dir.create(recursive: true);
  await file.copy(library.path);
  _check(library);
}

void _check(File library) {
  final echo = EchoProcessor.open(library.absolute.path);
  try {
    using((arena) {
      if (!echo.process(arena<Float>(480), arena<Float>(480), 10) ||
          echo.voiceProbability != 0 ||
          !echo.reset() ||
          echo.voiceProbability != 0) {
        throw StateError('AEC3 and voice detection failed on a silent frame.');
      }
    });
  } finally {
    echo.dispose();
  }
}
