import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'src/helpers.dart';
import 'src/speech_build.dart';
import 'src/voice_inventory.dart';

/// Runs only locally built release archives, using a disposable home and no
/// developer library paths. Model installation requires an explicit option.
Future<void> main(List<String> arguments) async {
  final args =
      (ArgParser()
            ..addOption('platform', mandatory: true)
            ..addOption('archive', mandatory: true)
            ..addFlag('install-test-pack', negatable: false))
          .parse(arguments);
  final target = hostAssetSubdir();
  if (args.option('platform') != target.replaceAll('/', '_')) {
    throw ArgumentError('Use the native runner for this archive.');
  }
  final archive = File(args.option('archive')!).absolute;
  final temp = await Directory.systemTemp.createTemp('bestie-voice-');
  try {
    final bundle = await Directory(p.join(temp.path, 'bundle')).create();
    final home = await Directory(p.join(temp.path, 'home')).create();
    final work = await Directory(p.join(temp.path, 'work')).create();
    final extract = await runCommand(speechTar, [
      '-xf',
      archive.path,
      '-C',
      bundle.path,
    ]);
    if (extract != 0) throw StateError('Could not extract ${archive.path}');
    verifyVoiceInventory(repoRoot().path, bundle.path, target);
    for (final doc in [
      'CREDITS.md',
      'LICENSE.md',
      'THIRD_PARTY_LICENSES.txt',
    ]) {
      final content = File(p.join(bundle.path, doc)).readAsStringSync();
      if (content.isEmpty) throw StateError('Empty $doc');
      if (doc == 'THIRD_PARTY_LICENSES.txt') {
        for (final name in ['miniaudio', 'NeMo-Speech.cpp', 'Sonora']) {
          if (!const LineSplitter().convert(content).contains(name)) {
            throw StateError('Missing $name notice.');
          }
        }
      }
    }

    final suffix = Platform.isWindows ? '.exe' : '';
    final environment = {
      for (final key in [
        'SystemRoot',
        'WINDIR',
        'COMSPEC',
        'LANG',
        'LC_ALL',
        'USER',
        'USERNAME',
      ])
        key: ?Platform.environment[key],
      'HOME': home.path,
      'USERPROFILE': home.path,
      'LOCALAPPDATA': home.path,
      'APPDATA': home.path,
      'TMPDIR': temp.path,
      'TEMP': temp.path,
      'TMP': temp.path,
      'PATH': Platform.isWindows
          ? p.join(Platform.environment['SystemRoot']!, 'System32')
          : '/usr/bin:/bin',
    };
    Future<void> check({bool install = false, bool models = false}) async {
      final result = await Process.run(
        p.join(bundle.path, 'bin', 'bestie$suffix'),
        ['--voice-self-test', if (install) '--install-test-pack'],
        workingDirectory: work.path,
        environment: environment,
        includeParentEnvironment: false,
      );
      stdout.write(result.stdout);
      if (result.exitCode != 0 ||
          !result.stdout.toString().contains(
            'Voice self-test passed (models: $models)',
          )) {
        throw StateError(
          'Packaged voice check failed (${result.exitCode}): '
          '${result.stderr}',
        );
      }
    }

    await check();
    if (args.flag('install-test-pack')) {
      await check(install: true, models: true);
    }
    final server = await Process.start(
      p.join(bundle.path, 'bin', 'bestie_server$suffix'),
      ['--bestie-dir', p.join(home.path, 'server')],
      workingDirectory: work.path,
      environment: environment,
      includeParentEnvironment: false,
    );
    final listening = Completer<void>();
    final logs = server.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          stderr.writeln(line);
          if (!listening.isCompleted &&
              line.contains('Listening on 127.0.0.1:')) {
            listening.complete();
          }
        });
    unawaited(server.stdout.drain<void>());
    var stopped = false;
    unawaited(
      server.exitCode.then((code) {
        stopped = true;
        if (!listening.isCompleted) {
          listening.completeError(StateError('Local server exited ($code)'));
        }
      }),
    );
    try {
      await listening.future.timeout(const Duration(minutes: 1));
      await check(models: args.flag('install-test-pack'));
      if (stopped) throw StateError('Server exited during speech processing.');
    } finally {
      if (!stopped) server.kill();
      await server.exitCode;
      await logs.cancel();
    }
  } finally {
    await temp.delete(recursive: true);
  }
}
