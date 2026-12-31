import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Reviewed together. For a version change, check every SDK archive's
/// share/licenses/nemo-speech tree, miniaudio's header, the linked crate
/// licences and the optional pack's model cards before updating the hashes.
const _reviewed = {
  'packages/ffi/miniaudio_dart/tool/release.json':
      '0f9e5545cb7f19c62c008acde5657018563b57a02d30028dc6549a85f5095aad',
  'packages/ffi/miniaudio_dart/miniaudio_callback/Cargo.toml':
      '3a6a0bc2c03ae7328228ce5bde62ef35b0eb3574c5f8bc021c2093c3c63cc095',
  'packages/ffi/miniaudio_dart/miniaudio_callback/Cargo.lock':
      '6243ee55554649cec2a86c13bf49a7b6f9c409e3d576434263295c58f3762e4c',
  'packages/ffi/nemo_speech_dart/tool/release.json':
      '98b70b5a856c4adc95083d667a452834fee3966aa021393577a5dfcf3433998b',
  'packages/ffi/nemo_speech_dart/nemo_speech_adapter/Cargo.toml':
      'ece19c69bb8b49f1e3c7a441a54415b7782db5dbf91396a1f157ec1f7d21523b',
  'packages/ffi/nemo_speech_dart/nemo_speech_adapter/Cargo.lock':
      'ea01f7a6460da4bce21e46d15c70f21c53e10836150c061878cd8900dc369957',
  'packages/ffi/webrtc_audio_processing_dart/webrtc_apm_bridge/Cargo.toml':
      '928a8d1649422cbccf43fe6ae5beb5ea2c91e1832cc3d4dd8d7f083aa8e3860c',
  'packages/ffi/webrtc_audio_processing_dart/webrtc_apm_bridge/Cargo.lock':
      '514d57dd7c3e11f3d5da386aee0fba485ced911fcafc277525d79010fc1dbb06',
  'assets/third_party_licenses/miniaudio.txt':
      'c13503b7309aa2a0c419ebdc90416a9f79aa268f25aae937ecf7a3c6aaf01bc8',
  'assets/third_party_licenses/NeMo-Speech.cpp.txt':
      'c408fc09d62b7e611fe28c76f4c57d6abfc9e4a725b4bfd5a6f634cb2c5b70fb',
  'assets/third_party_licenses/Sonora.txt':
      '111e70c330430fbc2742bf2659736045f1aefa3eb708c2f1c1c0b550174c013d',
  'assets/third_party_licenses/GPL-3.0.txt':
      '8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903',
  'assets/third_party_licenses/Microsoft-Visual-C++-Runtime.txt':
      'dd51a17531014334c22ed5ed11ec161022349d3310cac374b6f855b976d2a512',
  'assets/speech/manifest.json':
      '6e1b3ba4e0a0c9addf2f5406d2e4c8eab5e40284353c1ff12f57f1309375e58e',
};

/// Checks only vendored metadata. Release builds never download licence texts
/// or the optional models.
void verifySpeechNotices(String root) {
  const manifest = 'assets/speech/manifest.json';
  String read(String path) =>
      File('$root/$path').readAsStringSync().replaceAll('\r\n', '\n');

  void check(String path, String expected) {
    if (sha256.convert(utf8.encode(read(path))).toString() != expected) {
      throw StateError(
        'Speech pin or notice changed. Review $path before release.',
      );
    }
  }

  _reviewed.forEach(check);
  final pack = jsonDecode(read(manifest)) as Map<String, dynamic>;
  final notices = (pack['notices'] as Map).cast<String, String>();
  notices.forEach((file, digest) => check('assets/speech/$file', digest));
}
