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
      '0959b7e53f4b9583cdb6305b8f10fe691c7984412bb164e9c8cca600dc121c03',
  'packages/ffi/nemo_speech_dart/nemo_speech_adapter/Cargo.toml':
      'f5844e46cf2b9894712b63acbb698ce9c17d2ccb181d4b21d57c9a944cfe3958',
  'packages/ffi/nemo_speech_dart/nemo_speech_adapter/Cargo.lock':
      '8b5ee18378274bd9f2778d0bad6587aa28b8cabe1eafdfe50d2f2633b3dc72c7',
  'packages/ffi/ptts_dart/ptts_adapter/Cargo.toml':
      '4a837ee98e31eb0a7476c4292f8f87cd32b6326eb8c5a7d0ab958729114c329d',
  'packages/ffi/ptts_dart/ptts_adapter/Cargo.lock':
      '49be499713e1361f855b12165906e925405884ca132557d171ebf4f3cf498926',
  'packages/ffi/speech_worker/Cargo.toml':
      'e45c90d502b0601b8c794d2089d83c81619a0274435e9abd4dfa20144a58cb29',
  'packages/ffi/speech_worker/Cargo.lock':
      'ab092f1d2a502334f0c18b9365c8b5d6896471590db83b5c9e55c8a96eb26a36',
  'packages/ffi/webrtc_audio_processing_dart/webrtc_apm_bridge/Cargo.toml':
      '28c844266a83b2f296f8faf189751e19f49f0ca287b661c9867ec808c241e67f',
  'packages/ffi/webrtc_audio_processing_dart/webrtc_apm_bridge/Cargo.lock':
      '463a16774ffd7ac3084482e1db554837a87f476563812593543663f15667fd63',
  'assets/third_party_licenses/miniaudio.txt':
      'c13503b7309aa2a0c419ebdc90416a9f79aa268f25aae937ecf7a3c6aaf01bc8',
  'assets/third_party_licenses/NeMo-Speech.cpp.txt':
      '1985d908b3c6fa9453bcf339eafc05b719130004b75116179e72f0d8073069ef',
  'assets/third_party_licenses/ptts.txt':
      '87b8028a843ff6b277ec1e27bc9e74eb283749eeab80260955d3ea7b0aa5fcd7',
  'assets/third_party_licenses/Sonora.txt':
      '111e70c330430fbc2742bf2659736045f1aefa3eb708c2f1c1c0b550174c013d',
  'assets/third_party_licenses/GPL-3.0.txt':
      '8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903',
  'assets/third_party_licenses/Microsoft-Visual-C++-Runtime.txt':
      'dd51a17531014334c22ed5ed11ec161022349d3310cac374b6f855b976d2a512',
  'assets/speech/manifest.json':
      '8c3891dd180ae9463555b7511cc521e7ccaff8662b066558ae82ef0ab433f75f',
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

/// The archive must include the full reviewed texts, including linked crates.
void verifySpeechLicenseBundle(String root, String contents) {
  final bundle = contents.replaceAll('\r\n', '\n');
  for (final path in _reviewed.keys) {
    if (!path.startsWith('assets/third_party_licenses/')) continue;
    final text = File(
      '$root/$path',
    ).readAsStringSync().replaceAll('\r\n', '\n').trimRight();
    if (!bundle.contains(text)) {
      throw StateError('Missing or damaged license notice: $path');
    }
  }
}
