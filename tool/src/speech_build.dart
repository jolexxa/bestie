import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'helpers.dart';

Future<void> buildSpeechCrate(
  String crate, {
  Map<String, String>? nativeInputs,
}) => runSpeechBuild('cargo', [
  'build',
  '--locked',
  '--release',
  if (nativeInputs != null) ...['--features', 'native'],
  '--manifest-path',
  '$crate/Cargo.toml',
  '--target-dir',
  cargoTargetDir(Directory.current.path),
], env: nativeInputs);

Future<File> fetchSpeechInput(String url, String checksum) async {
  final file = File('build/speech/input/${p.url.basename(url)}').absolute;
  await file.parent.create(recursive: true);
  Future<bool> matches(File candidate) async {
    if (!candidate.existsSync()) return false;
    final actual = await sha256.bind(candidate.openRead()).single;
    return actual.toString() == checksum;
  }

  if (await matches(file)) return file;
  final temp = await file.parent.createTemp('download-');
  try {
    final part = File('${temp.path}/download');
    await runSpeechBuild('curl', [
      '-fsSL',
      '--retry',
      '3',
      '-o',
      part.path,
      url,
    ]);
    if (!await matches(part)) throw StateError('SHA-256 mismatch for $url');
    return await part.rename(file.path);
  } finally {
    await temp.delete(recursive: true);
  }
}

/// Git Bash may otherwise select GNU tar, which cannot extract zip files.
String get speechTar => Platform.isWindows
    ? p.join(Platform.environment['SystemRoot']!, 'System32', 'tar.exe')
    : 'tar';

bool reuseSpeechBinary(Set<String> hits, String name, void Function() check) {
  if (!hits.contains(name)) return false;
  try {
    check();
    stdout.writeln('Validated cached $name library.');
    return true;
  } on Object catch (error) {
    stderr.writeln('Cannot reuse $name ($error). Rebuilding.');
    return false;
  }
}

Future<void> runSpeechBuild(
  String command,
  List<String> args, {
  Map<String, String>? env,
}) async {
  final status = await runCommand(command, args, environment: env);
  if (status != 0) {
    throw ProcessException(command, args, 'build failed', status);
  }
}

String cmakePath(String path) => p.absolute(path).replaceAll(r'\', '/');
