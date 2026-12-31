import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:http/http.dart' as http;
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:server_lifecycle/server_lifecycle.dart';

import 'src/helpers.dart';
import 'src/mixer_fixture.dart';
import 'src/speech_build.dart';
import 'src/speech_notices.dart';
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
    final root = repoRoot().path;
    verifyVoiceInventory(root, bundle.path, target);
    verifyMixer(release: bundle.path);
    for (final doc in [
      'CREDITS.md',
      'LICENSE.md',
      'THIRD_PARTY_LICENSES.txt',
    ]) {
      final content = File(p.join(bundle.path, doc)).readAsStringSync();
      if (content.isEmpty) throw StateError('Empty $doc');
      if (doc == 'THIRD_PARTY_LICENSES.txt') {
        verifySpeechLicenseBundle(root, content);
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
        ['voice-self-test', if (install) '--install-test-pack'],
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
    final listening = Completer<int>();
    final address = RegExp(r'Listening on 127\.0\.0\.1:(\d+)');
    final logs = server.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          stderr.writeln(line);
          if (!listening.isCompleted) {
            final port = address.firstMatch(line)?.group(1);
            if (port != null) listening.complete(int.parse(port));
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
    // Hold the normal owner session so a busy runner can exceed the
    // startup grace while it processes speech.
    final client = LoopbackClient();
    try {
      const timeout = Duration(minutes: 1);
      final port = await listening.future.timeout(timeout);
      final request = http.Request('GET', loopbackUri(port, bestieSessionPath))
        ..headers[bestieOwnerPidHeader] = '$pid';
      final response = await client.send(request).timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw StateError(
          'Local server refused the session (${response.statusCode}).',
        );
      }
      await check(models: args.flag('install-test-pack'));
      final health = await ServerHealthProbe(
        client: client,
        healthPath: bestieHealthPath,
        timeout: const Duration(seconds: 10),
      ).health(port);
      if (health?.pid != server.pid) {
        throw StateError('Local server failed its check after speech.');
      }
    } finally {
      client.close();
      if (!stopped) server.kill();
      await server.exitCode;
      await logs.cancel();
    }
  } finally {
    await temp.delete(recursive: true);
  }
}
