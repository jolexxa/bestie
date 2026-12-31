import 'dart:convert';
import 'dart:io';

import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:path/path.dart' as p;
import 'package:speech_repository/speech_repository.dart';

import 'speech_notices.dart';

/// Reject incomplete SDKs, stale siblings, corrupt notices and bundled models.
void verifyVoiceInventory(String root, String bundle, String target) {
  verifySpeechNotices(root);
  final assets = switch (target) {
    'macos/arm64' => macOSAppAssets.speech,
    'linux/x64' => linuxAppAssets.speech,
    'windows/x64' => windowsAppAssets.speech,
    _ => throw UnsupportedError(target),
  };
  final sdk =
      jsonDecode(
            File(
              '$root/packages/ffi/nemo_speech_dart/tool/release.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final libraries = (sdk['targets'][target]['libraries'] as List)
      .cast<String>();
  final required = {...libraries, assets.nemo.path};
  final private = Directory(p.join(bundle, assets.nemo.bundleSubdir));
  for (final file in private.listSync(followLinks: false)) {
    if (file is! File ||
        file.lengthSync() == 0 ||
        !required.remove(p.basename(file.path))) {
      throw StateError('Unexpected or empty NeMo asset: ${file.path}');
    }
  }
  if (required.isNotEmpty) throw StateError('Missing NeMo files: $required');
  for (final asset in [assets.miniaudio, assets.webrtc, assets.ptts]) {
    final file = File(p.join(bundle, asset.bundleSubdir, asset.path));
    if (file.lengthSync() == 0) throw StateError('Empty library: ${file.path}');
  }
  final metadata = p.join(bundle, assets.pack.bundleSubdir, assets.pack.path);
  final manifest = SpeechPackStore(assets: metadata, root: '').read();
  final expected = {
    for (final voice in SpeechVoice.values) voice.pathIn('voices'),
  };
  for (final file in manifest.job.files) {
    if (p.dirname(file.relativePath) != 'voices') continue;
    if (!expected.remove(file.relativePath)) {
      throw StateError('Unlisted or duplicate voice: ${file.relativePath}');
    }
  }
  if (expected.isNotEmpty) throw StateError('Missing voice files: $expected');
  final names = manifest.metadata.keys.toSet();
  for (final file in Directory(metadata).listSync(followLinks: false)) {
    if (file is! File || !names.remove(p.basename(file.path))) {
      throw StateError('Unexpected file in speech metadata: ${file.path}');
    }
  }
  for (final file in Directory(
    bundle,
  ).listSync(recursive: true, followLinks: false)) {
    if (const {
      '.gguf',
      '.nemo',
      '.onnx',
      '.safetensors',
    }.contains(p.extension(file.path).toLowerCase())) {
      throw StateError('Model in release bundle: ${file.path}');
    }
  }
}
