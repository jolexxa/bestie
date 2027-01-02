import 'dart:convert';
import 'dart:io';

import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:path/path.dart' as p;
import 'package:posix_spawner/test_support.dart';
import 'package:process_host_posix/process_host_posix.dart';
import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

import 'provider.dart';

final class Sandbox {
  Sandbox(this.root);

  final Directory root;
  String get home => p.join(root.path, 'home');
  String get profile => p.join(home, '.bestie');
  String get work => p.join(root.path, 'workspace');
  String get temp => p.join(root.path, 'tmp');

  static Future<Sandbox> create(TestProvider provider) async {
    final env = Platform.environment;
    if (env.containsKey('CI')) fail('Local maintainer runs only.');
    if (!Platform.isMacOS && !Platform.isLinux) {
      fail('Requires a POSIX PTY. Windows sandbox setup needs host grants.');
    }
    final sandbox = Sandbox(
      await Directory.systemTemp.createTemp('bestie-e2e-'),
    );
    addTearDown(sandbox.dispose);
    for (final dir in [sandbox.temp, sandbox.work, sandbox.profile]) {
      await Directory(dir).create(recursive: true);
    }
    await File(p.join(sandbox.profile, 'bestie.json')).writeAsString(
      jsonEncode({
        ...await provider.start(),
        'app': {'sandboxAgentShell': true, 'sandboxNetworkTier': 'none'},
        'systemPromptOverride': 'Answer briefly. Never use tools.',
      }),
    );
    return sandbox;
  }

  Future<AgentTerminal> launch() async {
    final spawner = await const RepoSpawnerLocator().locate();
    if (spawner == null) fail('Run dart run melos run build:spawner.');
    final host = ProcessHostTerminalHost(
      PosixProcessHost(spawnerBinaryPath: spawner),
    );
    final script = p.absolute('../bestie/bin/bestie.dart');
    if (!File(script).existsSync()) {
      fail('Run via melos exec --scope=bestie_e2e.');
    }
    final dart = Platform.resolvedExecutable;
    final env = Platform.environment;
    return switch (await host.spawn(
      rows: 34,
      cols: 112,
      scrollbackBytes: 0,
      workingDirectory: work,
      environment: {
        'HOME': home,
        'TMPDIR': temp,
        'TERM': 'xterm-256color',
        'LANG': 'en_US.UTF-8',
        'NOCTERM_TRUECOLOR': '1',
        'PATH': '${p.dirname(dart)}:/usr/bin:/bin:/usr/sbin:/sbin',
        'PUB_CACHE': env['PUB_CACHE'] ?? p.join(env['HOME']!, '.pub-cache'),
      },
      executable: dart,
      arguments: ['run', p.normalize(script), 'chat'],
      launchMode: ShellLaunchMode.raw,
      forwardHostResize: false,
      superviseTree: true,
    )) {
      TerminalSpawnSucceeded(:final terminal) => terminal,
      TerminalSpawnFailed(:final failure) => fail('PTY spawn failed: $failure'),
    };
  }

  Future<void> dispose() async {
    final path = p.join(profile, 'run', 'server.lock');
    if (File(path).existsSync()) {
      final elapsed = Stopwatch()..start();
      while (true) {
        final lock = ProcessLock.tryAcquire(path);
        if (lock != null) {
          lock.release();
          break;
        }
        if (elapsed.elapsed > const Duration(seconds: 45)) {
          fail('Server still holds $path. Kept ${root.path}');
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    await root.delete(recursive: true);
  }
}
