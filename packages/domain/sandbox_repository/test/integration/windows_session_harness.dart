import 'dart:io';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:file/local.dart';
import 'package:process_host/process_host.dart';
import 'package:process_host_windows/process_host_windows.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:win32_dart/win32_dart.dart';

void _check(bool ok, String what) {
  if (!ok) throw StateError(what);
  stdout.writeln('PASS $what');
}

Future<SandboxWindows> _backend() async {
  final worker = await Win32SandboxWorker.spawn();
  return SandboxWindows((worker as SandboxWorkerCreateSucceeded).worker);
}

Future<void> main(List<String> args) async {
  const fs = LocalFileSystem();
  final orphan = args.length == 4;
  final root = orphan
      ? Directory(args[1])
      : Directory(
          Directory.systemTemp
              .createTempSync('bestie_sandbox_')
              .resolveSymbolicLinksSync(),
        );
  final ws = orphan ? args[2] : root.createTempSync('workspace').path;
  final extra = orphan ? args[3] : root.createTempSync('extra').path;
  final store = SandboxGrantStore(
    file: '${root.path}/grants.json',
    fileSystem: fs,
  );
  final host = WindowsProcessHost(conptyLibraryPath: args.first);
  const model = SandboxPlatformModel(
    systemReadRoots: [],
    systemWriteRoots: [],
    includesHome: false,
    includesTemp: false,
    secretHomePaths: [],
  );
  final platform = WindowsPlatform(
    architecture: OSArchitecture.windowsX64,
    homeDir: root.path,
    workingDirectory: ws,
    tempDir: '',
    bestieDir: '',
    configFile: '',
    conversationsDir: '',
    curlLibraryPath: '',
    caCertPath: '',
    creditsPath: '',
    serverExecutable: const ProgramCommand(executable: ''),
  );
  SandboxPolicy policy(
    List<String> paths, {
    NetworkTier tier = NetworkTier.none,
  }) => SandboxPolicy(
    platform: platform,
    model: model,
    workspace: ws,
    programRoots: const [],
    saved: paths,
    network: tier,
    scope: GrantScope.session,
  );
  Future<SandboxRepositoryForWindows> open() async {
    final backend = await _backend();
    final repo = SandboxRepositoryForWindows(
      sandboxBackend: backend,
      store: store,
      locks: SandboxLocks(fs.file('${store.file}.lock')),
      bestieReadCapabilitySid: backend.capabilitySid('bestie.read.harness')!,
      readPolicy: model.sharedReads(platform.paths, []),
      targets: const SandboxTargets(windowsFileIdentity),
    )..configure(policy(orphan ? [extra] : []));
    if (await repo.readiness.firstWhere((s) => s is SandboxSettled)
        is SandboxAwaitingInitialization) {
      await repo.initialize();
    }
    return repo;
  }

  Future<WindowsSandbox> next(SandboxRepository repo) async {
    final result = await repo.confine();
    if (result is ConfinementRefused) throw StateError(result.reason);
    return (result as Confined).sandbox as WindowsSandbox;
  }

  final first = await open();
  final held = File('$ws/held.txt');
  bool locked() {
    if (!held.existsSync()) return false;
    try {
      held.renameSync('$ws/released.txt');
      return false;
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode != 32) rethrow;
      return true;
    }
  }

  if (orphan) {
    File('$ws/child.cmd').writeAsStringSync(
      '@echo off\r\ncall :hold > held.txt\r\nexit /b\r\n:hold\r\n'
      'echo ready > ready.txt\r\n'
      'for /l %%i in (1,1,1000000) do if not exist ready.txt exit /b\r\n',
    );
    final spawn = host.piped(
      environment: Platform.environment,
      executable: r'C:\Windows\System32\cmd.exe',
      arguments: const [
        '/d',
        '/q',
        '/c',
        r'start /b C:\Windows\System32\cmd.exe /d /c child.cmd',
      ],
      sandbox: await next(first),
    );
    if (spawn is ProcessSpawnFailed) throw StateError('${spawn.failure}');
    final shell = (spawn as ProcessSpawnSucceeded).process;
    await shell.exit.timeout(const Duration(seconds: 30));
    for (var i = 0; i < 100 && !File('$ws/ready.txt').existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!locked()) throw StateError('detached child did not hold file');
    exit(23);
  }
  final child = await Process.run(Platform.resolvedExecutable, [
    if (Platform.script.path.endsWith('.dart')) 'run',
    Platform.script.toFilePath(),
    args.first,
    root.path,
    ws,
    extra,
  ]);
  SandboxRepositoryForWindows? peer;
  String? onlineSid;
  try {
    _check(child.exitCode == 23, 'abrupt exit ${child.stderr}');
    _check(held.existsSync() && !locked(), 'crash stops detached descendant');
    SandboxGrants state() => (store.read() as StoreLoaded<SandboxGrants>).value;
    _check(state().sessions.length == 2, 'abandoned lease recorded');
    final abandoned = state().sessions.last.id;
    final second = peer = await open();
    _check(
      state().sessions.length == 2 &&
          state().sessions.every((s) => s.id != abandoned),
      'only abandoned session reclaimed',
    );
    final a = await next(first);
    final b = await next(second);
    _check(
      a.containerSid != b.containerSid && a.tempDir != b.tempDir,
      'distinct profiles',
    );
    _check(a.capabilitySids.first == b.capabilitySids.first, 'workspace cache');
    await _write(host, a, ws, 'terminal', allowed: true, terminal: true);
    await _write(host, b, ws, 'piped', allowed: true);
    await _write(host, b, a.tempDir, 'private', allowed: false);
    await _write(host, a, extra, 'before', allowed: false);
    await _reads(host, first, b, extra);
    final ask = first.evaluate(extra) as NeedsConsent;
    final candidate = await first.prepareGrant(ask) as GrantCandidate;
    final result = await first.finishGrant(
      candidate,
      first.validateGrant(candidate) ?? const PolicyApplied(),
    );
    if (result is PolicyRejected) throw StateError(result.reason);
    final wide = await next(first);
    await _write(host, wide, extra, 'during', allowed: true);
    final narrow = await next(second);
    await _write(host, narrow, extra, 'sibling', allowed: false);
    await _descendants(host, narrow, wide, extra);
    second.configure(policy([extra]));
    final saved = await next(second);
    _check(
      wide.capabilitySids.last != saved.capabilitySids.last,
      'private trustees',
    );
    final running = host.piped(
      environment: Platform.environment,
      executable: r'C:\Windows\System32\cmd.exe',
      arguments: const ['/q', '/d'],
      sandbox: wide,
    );
    final process = (running as ProcessSpawnSucceeded).process;
    try {
      await first.forget();
      process.writeString('echo test > $extra\\running.txt\r\nexit\r\n');
      await process.exit.timeout(const Duration(seconds: 30));
      _check(
        File('$extra\\running.txt').existsSync(),
        'running process retains approval',
      );
    } finally {
      await process.close();
    }
    await _write(host, await next(first), extra, 'after', allowed: false);
    await _write(host, saved, extra, 'still', allowed: true);
    second.configure(policy([extra], tier: NetworkTier.local));
    final local = await next(second);
    onlineSid = local.containerSid;
    _check(local.containerSid != saved.containerSid, 'loopback profile');
    await _network(host, local, NetworkTier.local);
    await _network(host, await next(first), NetworkTier.none);
    second.configure(policy([extra], tier: NetworkTier.all));
    final unrestricted = await next(second);
    _check(unrestricted.containerSid == onlineSid, 'reuses online profile');
    await _network(host, unrestricted, NetworkTier.all);
    second.configure(policy([extra]));
    final offline = await next(second);
    await _network(host, offline, NetworkTier.none);
    final reset = await first.reset();
    _check(
      reset is ResetBlocked && first.readiness.value is SandboxReady,
      'reset rejects live peer',
    );
    _check(await first.dispose() is PolicyApplied, 'first disposal');
    await _write(host, offline, extra, 'survivor', allowed: true);
  } finally {
    if (peer == null) {
      await first.reset();
    } else {
      _check(await peer.dispose() is PolicyApplied, 'second disposal');
    }
    await first.dispose();
    final state = (store.read() as StoreLoaded<SandboxGrants>).value;
    _check(state.sessions.isEmpty, 'session cleanup');
    root.deleteSync(recursive: true);
    if (onlineSid != null) {
      _check(!_exempt(onlineSid), 'loopback exemption removed on close');
    }
  }
}

Future<void> _descendants(
  WindowsProcessHost host,
  WindowsSandbox narrow,
  WindowsSandbox wide,
  String extra,
) async {
  final target = File('$extra\\nested.txt');
  File('${narrow.workingDirectory}\\nested.cmd').writeAsStringSync(
    '@echo off\r\n'
    'echo granted> "${target.path}"\r\n'
    'echo child-finished\r\n',
  );
  const command =
      r'start /b /wait C:\Windows\System32\cmd.exe /d /c nested.cmd';
  final denied = await _command(host, narrow, command);
  _check(
    denied.contains('child-finished') && !target.existsSync(),
    'descendant cannot use a peer session grant',
  );
  final approved = await _command(host, wide, command);
  _check(
    approved.contains('child-finished') &&
        target.readAsStringSync().trim() == 'granted',
    'same descendant inherits its own session grant',
  );
}

Future<void> _write(
  WindowsProcessHost host,
  WindowsSandbox sandbox,
  String path,
  String label, {
  required bool allowed,
  bool terminal = false,
}) async {
  final file = File('$path\\$label.txt');
  final result = await _command(
    host,
    sandbox,
    'echo test > ${file.path}',
    terminal: terminal,
  );
  _check(
    file.existsSync() == allowed,
    '$label write allowed=$allowed ($result)',
  );
}

Future<String> _command(
  WindowsProcessHost host,
  WindowsSandbox sandbox,
  String command, {
  bool terminal = false,
}) async {
  const exe = r'C:\Windows\System32\cmd.exe';
  final args = ['/d', '/c', command];
  final spawn = terminal
      ? host.terminal(
          environment: Platform.environment,
          executable: exe,
          arguments: args,
          launchMode: ShellLaunchMode.raw,
          forwardHostResize: false,
          sandbox: sandbox,
        )
      : host.piped(
          environment: Platform.environment,
          executable: exe,
          arguments: args,
          sandbox: sandbox,
        );
  if (spawn is ProcessSpawnFailed) throw StateError('${spawn.failure}');
  final process = (spawn as ProcessSpawnSucceeded).process;
  final output = process.stdout.expand((b) => b).toList();
  final errors = process.stderr.expand((b) => b).toList();
  try {
    await process.exit.timeout(const Duration(seconds: 30));
  } finally {
    await process.close();
  }
  return String.fromCharCodes([...await output, ...await errors]).trim();
}

Future<void> _reads(
  WindowsProcessHost host,
  SandboxRepository repo,
  WindowsSandbox peer,
  String dir,
) async {
  final file = File('$dir\\one.txt')..writeAsStringSync('allowed');
  final sibling = File('$dir\\two.txt')..writeAsStringSync('sibling');
  Future<WindowsSandbox> current() async =>
      ((await repo.confine()) as Confined).sandbox as WindowsSandbox;
  Future<void> allow(String path, AccessMode mode) async {
    final ask = repo.evaluate(path, mode: mode) as NeedsConsent;
    final candidate = await repo.prepareGrant(ask) as GrantCandidate;
    final result = await repo.finishGrant(
      candidate,
      repo.validateGrant(candidate) ?? const PolicyApplied(),
    );
    if (result is PolicyRejected) throw StateError(result.reason);
  }

  await allow(file.path, AccessMode.read);
  final exact = await current();
  Future<String> probe(WindowsSandbox box, String script) {
    File(
      '${box.workingDirectory}\\probe.cmd',
    ).writeAsStringSync('@echo off\r\n$script\r\n');
    return _command(host, box, 'probe.cmd');
  }

  Future<String> read(WindowsSandbox box, File target) =>
      probe(box, 'more < "${target.path}"');
  final output = await read(exact, file);
  _check(output.contains('allowed'), 'file read ($output)');
  _check(!(await read(exact, sibling)).contains('sibling'), 'sibling denied');
  _check(!(await read(peer, file)).contains('allowed'), 'peer denied');
  await probe(exact, 'echo changed > "${file.path}"');
  _check(file.readAsStringSync() == 'allowed', 'file remains read only');
  File('$dir\\save.txt')
    ..writeAsStringSync('saved')
    ..renameSync(file.path);
  final refreshed = await current();
  _check((await read(refreshed, file)).contains('saved'), 'safe editor save');
  _check(
    exact.capabilitySids.last != refreshed.capabilitySids.last,
    'fresh file capability',
  );
  await allow(dir, AccessMode.read);
  _check(
    (await read(await current(), sibling)).contains('sibling'),
    'tree read',
  );
  await allow(dir, AccessMode.write);
  await _write(host, await current(), dir, 'widened', allowed: true);
  _check(await repo.forget() is PolicyApplied, 'forget writes only');
  final reduced = await current();
  _check((await read(reduced, sibling)).contains('sibling'), 'retained read');
  await _write(host, reduced, dir, 'downgraded', allowed: false);
  _check(
    await repo.forget(mode: AccessMode.read) is PolicyApplied,
    'forget reads',
  );
  _check(
    !(await read(await current(), file)).contains('saved'),
    'read revoked',
  );
}

bool _exempt(String sid) {
  final list = LoopbackExemptions(win32).list() as LoopbackExemptionListed;
  return list.containerSids.contains(sid);
}

Future<void> _network(
  WindowsProcessHost host,
  WindowsSandbox sandbox,
  NetworkTier tier,
) async {
  final network = (sandbox as ConfinedSandbox).enforcement.network;
  final expected =
      switch (Platform.environment['BESTIE_TEST_WINDOWS_LOOPBACK']) {
        'allowed' => tier != NetworkTier.none,
        'denied' => false,
        null => tier != NetworkTier.none && network is NetworkConfined,
        _ => throw ArgumentError(
          'Expected allowed or denied for BESTIE_TEST_WINDOWS_LOOPBACK',
        ),
      };
  final enforcement = switch (tier) {
    NetworkTier.local when !expected => const NetworkIneligibleForConfinement(
      NetworkTier.local,
      'loopback needs Developer Mode',
    ),
    NetworkTier.all when !expected => const NetworkPartiallyConfined(
      NetworkTier.all,
      'loopback',
      'localhost needs Developer Mode',
    ),
    _ => NetworkConfined(tier),
  };
  _check(network == enforcement, '$tier enforcement: $network');
  _check(
    sandbox.capabilitySids.contains(capabilityInternetClientSid) ==
        (tier == NetworkTier.all),
    '$tier internet capability',
  );
  _check(_exempt(sandbox.containerSid) == expected, '$tier exemption');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var hit = false;
  server.listen((request) async {
    hit = true;
    await request.response.close();
  });
  try {
    final runner = ProcessRunner(host: host, environment: Platform.environment);
    final result = await runner.runCaptured(
      r'C:\Windows\System32\curl.exe',
      arguments: [
        '--noproxy',
        '*',
        '-sS',
        '-m',
        '5',
        'http://127.0.0.1:${server.port}/',
      ],
      sandbox: sandbox,
    );
    if (result is ProcessCaptureNotStarted) {
      throw StateError('${result.failure}');
    }
    final captured = result as ProcessCaptureCompleted;
    final connected = switch (captured.exit) {
      ProcessExited(code: 0) => true,
      ProcessExited(code: 7 || 28) => false,
      _ => throw StateError(
        'curl failed: ${String.fromCharCodes(captured.stderr)}',
      ),
    };
    _check(
      hit == expected && connected == expected,
      '$tier loopback allowed=$expected (hit=$hit, ${captured.exit})',
    );
  } finally {
    await server.close(force: true);
  }
}
