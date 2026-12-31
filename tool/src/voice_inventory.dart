import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';
import 'package:model_downloader/model_downloader.dart';
import 'package:path/path.dart' as p;
import 'package:sound_effects_client/sound_effects_client.dart';
import 'package:speech_repository/speech_repository.dart';

import 'helpers.dart';
import 'speech_notices.dart';

/// Reject incomplete SDKs, stale siblings, corrupt notices and bundled models.
void verifyVoiceInventory(String root, String bundle, String target) {
  verifySpeechNotices(root);
  final platform = switch (target) {
    'macos/arm64' => macOSAppAssets,
    'linux/x64' => linuxAppAssets,
    'windows/x64' => windowsAppAssets,
    _ => throw UnsupportedError(target),
  };
  final assets = platform.speech;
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
  for (final asset in [platform.audio.miniaudio, assets.webrtc, assets.ptts]) {
    final file = File(p.join(bundle, asset.bundleSubdir, asset.path));
    if (file.lengthSync() == 0) throw StateError('Empty library: ${file.path}');
  }
  _verifySounds(root, bundle, target, platform.audio);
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

void _verifySounds(
  String root,
  String bundle,
  String target,
  AudioAssets audio,
) {
  final sounds = audio.sounds;
  final source = p.join(root, 'assets', sounds.path);
  final shipped = Directory(p.join(bundle, sounds.bundleSubdir, sounds.path));
  final required = {
    'README.md',
    for (final sound in SoundEffect.values) sound.fileName,
  };
  final clips = <File>[];
  for (final entry in shipped.listSync(followLinks: false)) {
    final name = p.basename(entry.path);
    if (entry is! File || !required.remove(name) || entry.lengthSync() == 0) {
      throw StateError('Unexpected or empty sound asset: ${entry.path}');
    }
    if (name == 'README.md') continue;
    final original = File(p.join(source, name));
    if (sha256.convert(original.readAsBytesSync()) !=
        sha256.convert(entry.readAsBytesSync())) {
      throw StateError('Sound does not match its source: $name');
    }
    clips.add(entry);
  }
  if (required.isNotEmpty) throw StateError('Missing sound assets: $required');
  if (target != hostAssetSubdir()) return;

  final asset = audio.miniaudio;
  final library = DynamicLibrary.open(
    p.join(bundle, asset.bundleSubdir, asset.path),
  );
  try {
    final bindings = MiniaudioBindings(library);
    for (final clip in clips) {
      using((arena) {
        if (NativeClip.load(bindings, arena, clip.readAsBytesSync()) == null) {
          throw StateError('Invalid 48 kHz mono PCM16 WAV: ${clip.path}');
        }
      });
    }
  } finally {
    library.close();
  }
}
