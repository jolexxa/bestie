import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:path/path.dart' as p;

import 'helpers.dart';
import 'speech_build.dart';

const _audio = 'packages/ffi/miniaudio_dart';
const _nemo = 'packages/ffi/nemo_speech_dart';
const _ptts = 'packages/ffi/ptts_dart';
const _build = 'build/speech';

Map<String, dynamic> _release(String package) =>
    jsonDecode(File('$package/tool/release.json').readAsStringSync())
        as Map<String, dynamic>;

void _copy(String source, String folder) {
  Directory(folder).createSync(recursive: true);
  File(source).copySync(p.join(folder, p.basename(source)));
}

void _check(String package, String filename) {
  final library = package == _nemo
      ? openNemoLibrary(p.absolute(filename))
      : DynamicLibrary.open(p.absolute(filename));
  try {
    for (final symbol in File('$package/exports.txt').readAsLinesSync()) {
      if (!library.providesSymbol(symbol)) {
        throw StateError('Missing $symbol in $filename');
      }
    }
  } finally {
    library.close();
  }
  // A second call must be able to load the SDK in the same process.
  if (package == _nemo && Platform.isWindows) {
    openNemoLibrary(p.absolute(filename)).close();
  }
}

Future<void> stageSpeechAssets(String os, String arch, Set<String> hits) async {
  final target = '$os/$arch';
  final audio = _release(_audio);
  final nemo = _release(_nemo);
  final sdk = nemo['targets'][target] as Map<String, dynamic>?;
  if (sdk == null) throw UnsupportedError('No NeMo CPU archive for $target.');
  stdout.writeln(
    'Building miniaudio ${audio["version"]}, NeMo ${nemo["version"]} and ptts for $target.',
  );
  final header = await fetchSpeechInput(
    audio['url'] as String,
    audio['sha256'] as String,
  );
  final archive = await fetchSpeechInput(
    '${nemo["url"]}${sdk["archive"]}',
    sdk['sha256'] as String,
  );
  final binaries = '${cargoTargetDir(Directory.current.path)}/release';
  final windows = os == 'windows';
  final prefix = windows ? '' : 'lib';
  final extension = windows
      ? 'dll'
      : os == 'macos'
      ? 'dylib'
      : 'so';
  final device = '${prefix}bestie_miniaudio.$extension';
  final adapter = '${prefix}nemo_speech_adapter.$extension';
  final synthesis = '${prefix}ptts_adapter.$extension';
  final dir = Directory('$_build/sdk-${sdk["sha256"]}').absolute;
  if (!dir.existsSync()) {
    final temp = await dir.parent.createTemp('sdk-');
    try {
      await runSpeechBuild(speechTar, [
        '-xf',
        archive.path,
        '--strip-components=1',
        '-C',
        temp.path,
      ]);
      await temp.rename(dir.path);
    } finally {
      if (temp.existsSync()) await temp.delete(recursive: true);
    }
  }
  _copy(header.path, '$_audio/build/headers');
  _copy('${dir.path}/include/nemo_speech/asr.h', '$_nemo/build/headers');
  final deviceDir = '$_audio/assets/native/$target';
  if (!reuseSpeechBinary(
    hits,
    'miniaudio',
    () => _check(_audio, '$deviceDir/$device'),
  )) {
    await buildSpeechCrate(
      '$_audio/miniaudio_callback',
      nativeInputs: {'MINIAUDIO_HEADER': header.path},
    );
    final rust = windows ? 'miniaudio_callback.lib' : 'libminiaudio_callback.a';
    const build = '$_build/device';
    await runSpeechBuild('cmake', [
      '-S',
      _audio,
      '-B',
      build,
      '-DCMAKE_BUILD_TYPE=Release',
      if (windows)
        '-DCMAKE_RUNTIME_OUTPUT_DIRECTORY_RELEASE=${cmakePath(build)}/Release',
      '-DMINIAUDIO_HEADER=${cmakePath(header.path)}',
      '-DCALLBACK_ARCHIVE=${cmakePath(binaries)}/$rust',
    ]);
    await runSpeechBuild('cmake', ['--build', build, '--config', 'Release']);
    final binary = windows ? '$build/Release/$device' : '$build/$device';
    _check(_audio, binary);
    _copy(binary, deviceDir);
  }

  final stage = '$_nemo/assets/native/$target';
  final libs = windows ? 'bin' : 'lib';
  for (final file in (sdk['libraries'] as List).cast<String>()) {
    _copy('${dir.path}/$libs/$file', stage);
  }
  if (!reuseSpeechBinary(
    hits,
    'nemo',
    () => _check(_nemo, '$stage/$adapter'),
  )) {
    await buildSpeechCrate(
      '$_nemo/nemo_speech_adapter',
      nativeInputs: {'NEMO_SDK': dir.path},
    );
    _copy('$binaries/$adapter', stage);
    _check(_nemo, '$stage/$adapter');
  }
  // The entire SDK directory ships. Retire the old synthesizer on upgrades.
  final obsolete = switch (os) {
    'windows' => 'nemo_speech_tts.dll',
    'macos' => 'libnemo_speech_tts.1.dylib',
    _ => 'libnemo_speech_tts.so.1',
  };
  final legacy = File('$stage/$obsolete');
  if (legacy.existsSync()) legacy.deleteSync();

  final output = '$_ptts/assets/native/$target';
  if (!reuseSpeechBinary(
    hits,
    'ptts',
    () => _check(_ptts, '$output/$synthesis'),
  )) {
    await buildSpeechCrate('$_ptts/ptts_adapter');
    _check(_ptts, '$binaries/$synthesis');
    _copy('$binaries/$synthesis', output);
  }
}
