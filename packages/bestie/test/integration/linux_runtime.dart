// Strict Linux integration run. Arguments are the expected procfs mode,
// spawner, Brush and editor paths. Run as a regular user.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:config_repository/testing.dart';
import 'package:file/local.dart';
import 'package:posix_dart/posix_dart.dart' show posixFileIdentity;
import 'package:process_host/process_host.dart';
import 'package:process_host_posix/process_host_posix.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_linux/sandbox_linux.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _RejectedProgram implements PosixSandbox {
  const _RejectedProgram();

  @override
  Uint8List get confineProgram =>
      utf8.encode('sandbox/2\x00invalid\x00all\x00');
}

void _check(bool ok, String scenario) {
  if (!ok) throw StateError(scenario);
  stdout.writeln('PASS $scenario');
}

Future<void> main(List<String> args) async {
  final mode = ProcfsMode.values.byName(args[0]);
  final spawner = File(args[1]).resolveSymbolicLinksSync();
  final brush = File(args[2]).resolveSymbolicLinksSync();
  final editor = File(args[3]).resolveSymbolicLinksSync();
  final home = Directory(
    Platform.environment['HOME']!,
  ).createTempSync('sandbox_');
  try {
    final workspace = home.createTempSync('work_').path;
    final secret = File('${home.path}/.ssh/secret')
      ..createSync(recursive: true)
      ..writeAsStringSync('secret');
    Link('${home.path}/processes').createSync('/proc');
    final dart = File(Platform.resolvedExecutable);
    Link('${home.path}/sdk').createSync(dart.parent.parent.path);
    final platform = LinuxPlatform(
      architecture: OSArchitecture.linuxX64,
      homeDir: home.path,
      tempDir: '/tmp',
      workingDirectory: workspace,
      bestieDir: '${home.path}/.bestie',
      configFile: '${home.path}/.bestie/bestie.json',
      conversationsDir: '${home.path}/.bestie/conversations',
      curlLibraryPath: '',
      caCertPath: '',
      creditsPath: '',
      serverExecutable: const ProgramCommand(executable: ''),
    );
    const fs = LocalFileSystem();
    final backend = SandboxLinux(
      fileSystem: fs,
      kernelProbe: RealKernelProbe(fileSystem: fs, spawnerBinaryPath: spawner),
    );
    final host = PosixProcessHost(spawnerBinaryPath: spawner);
    final environment = {'HOME': home.path, 'PATH': '/usr/bin:/bin'};
    final runner = ProcessRunner(host: host, environment: environment);
    final rejected = await runner.runCaptured(
      '/bin/sh',
      arguments: const ['-c', 'echo UNCONFINED'],
      sandbox: const _RejectedProgram(),
    );
    _check(
      rejected is ProcessCaptureCompleted &&
          rejected.exit is ProcessSupervisorLost &&
          rejected.stdout.isEmpty,
      'incompatible confinement refused before exec',
    );
    for (final tier in NetworkTier.values) {
      final spec = SandboxPlatformModel.linux.baseline(
        platform: platform,
        workspaceRoot: workspace,
        programRoots: [File(brush).parent.path, File(editor).parent.path],
        network: tier,
      );
      final acquired = await backend.acquire(spec);
      if (acquired is! SandboxAcquired) {
        throw StateError('Acquisition failed: $acquired');
      }
      final sandbox = acquired.sandbox;
      _check(acquired.enforcement.procfs == mode, '$tier $mode');
      final loopbackUnavailable =
          acquired.enforcement.network is NetworkIneligibleForConfinement;
      final effective = loopbackUnavailable ? NetworkTier.none : tier;
      _check(
        loopbackUnavailable ==
            (mode == ProcfsMode.closed && tier == NetworkTier.local),
        'loopback eligibility',
      );
      await _network(runner, sandbox, effective);
      if (tier != NetworkTier.all) {
        await backend.release(sandbox);
        continue;
      }
      await _sharedMemory(runner, sandbox, mode);
      final hostMarker = File('/proc/$pid/cmdline');
      _check(
        hostMarker.readAsStringSync().contains('linux_runtime.dart'),
        'host control',
      );
      final isolation =
          r'if cat "$HOME/.ssh/secret" || echo x > "$HOME/unapproved"; then exit 1; fi; '
          'if grep -aq linux_runtime.dart /proc/$pid/cmdline; then exit 2; fi; '
          'if cat /proc/cpuinfo || cat /proc/meminfo; then exit 3; fi; '
          'echo confined';
      final exposed = await runner.runCaptured(
        '/bin/sh',
        arguments: ['-c', isolation],
        sandbox: sandbox,
      );
      _check(
        _success(exposed, 'confined') &&
            !File('${home.path}/unapproved').existsSync() &&
            secret.readAsStringSync() == 'secret',
        'host and filesystem isolation',
      );
      final created = await runner.runCaptured(
        editor,
        stdin: utf8.encode(
          jsonEncode({
            'action': 'create',
            'path': '$workspace/out',
            'contents': 'ok',
          }),
        ),
        sandbox: sandbox,
      );
      _check(
        _success(created, 'created') &&
            File('$workspace/out').readAsStringSync() == 'ok',
        'editor',
      );
      if (mode == ProcfsMode.closed) {
        final failed = await runner.runCaptured(
          '/bin/sh',
          arguments: const ['-c', 'cat /proc/self/maps'],
          sandbox: sandbox,
        );
        _check(
          failed is ProcessCaptureCompleted &&
              failed.stdout.isEmpty &&
              (sandbox as SandboxRuntimeDiagnostics).runtimeHint(
                    utf8.decode(failed.stderr),
                  ) !=
                  null,
          'closed procfs diagnostic',
        );
        final result = await runner.runCaptured(
          '/bin/sh',
          arguments: ['-c', r'cat "$HOME/processes/self/maps"'],
          sandbox: sandbox,
        );
        _check(
          result is ProcessCaptureCompleted &&
              result.exit is ProcessExited &&
              (result.exit as ProcessExited).code != 0 &&
              result.stdout.isEmpty,
          'closed procfs via alias',
        );
      } else {
        final script = File('$workspace/maps.dart')..writeAsStringSync(_script);
        for (final terminal in [false, true]) {
          await _run(host, sandbox, environment, terminal, dart.path, [
            script.path,
          ], 'MAPS_OK');
          for (final flag in ['', ' nested']) {
            await _run(host, sandbox, environment, terminal, brush, [
              '-c',
              '"${dart.path}" "${script.path}"$flag',
            ], flag.isEmpty ? 'MAPS_OK' : 'NESTED_OK');
          }
        }
        final orphan = await runner
            .runCaptured(
              '/bin/sh',
              arguments: const ['-c', 'sleep 90 & echo END'],
              sandbox: sandbox,
            )
            .timeout(const Duration(seconds: 20));
        _check(_success(orphan, 'END'), 'orphan cleanup and pipe EOF');
        await _signals(host, sandbox, environment);
      }
      await backend.release(sandbox);
    }
    await _liveConfig(backend, platform, runner, brush, home);
  } finally {
    home.deleteSync(recursive: true);
  }
}

Future<void> _liveConfig(
  SandboxLinux backend,
  LinuxPlatform platform,
  ProcessRunner runner,
  String brush,
  Directory home,
) async {
  final config = FakeConfigRepository();
  final keys = SandboxConfigKeys.defaults();
  final repository = SandboxRepository(
    backend,
    targets: const SandboxTargets(posixFileIdentity),
  );
  final session = SandboxUseCase(
    approvals: ApprovalRepository(),
    sandboxes: repository,
    config: config,
    configKeys: keys,
    sandboxModel: SandboxPlatformModel.linux,
  );
  try {
    session.setupSandbox(
      platform: platform,
      programRoots: [File(brush).parent.path],
    );
    final extra = home.createTempSync('grant_');
    Future<Sandbox> next() async =>
        (await repository.confine() as Confined).sandbox;
    Future<bool> write(String name) async {
      final result = await runner.runCaptured(
        brush,
        arguments: ['-c', 'echo ok > "${extra.path}/$name" && echo DONE'],
        sandbox: await next(),
      );
      return _success(result, 'DONE');
    }

    _check(!await write('before'), 'ungranted write denied');
    config.set(keys.sandboxWriteGrants.global, [extra.path]);
    _check(await write('allowed'), 'next shell picks up write grant');
    config.seed({
      keys.sandboxWriteGrants.global: <String>[],
      keys.sandboxNetworkTier.global: NetworkTier.none,
    });
    _check(
      !await write('after') && !File('${extra.path}/after').existsSync(),
      'next shell respects revocation',
    );
    await _network(runner, await next(), NetworkTier.none);
    final cache = Directory('${extra.path}/cache/new');
    final job = await session.respond(
      ToolCallInvocation(
        identity: const ToolCallIdentity(
          conversationId: 'test',
          agentId: 'primary',
          responseId: 'r',
          callId: 'cache',
        ),
        toolName: requestWriteAccessName,
        outputPath: '${home.path}/out',
        maxOutputChars: 1000,
        arguments: {'path': cache.path, 'reason': 'cache'},
      ),
      _Dispatch(),
    );
    final request = session.pendingApproval.value!;
    _check(
      request is FilesystemApproval && request.create && !cache.existsSync(),
      'creation awaits consent',
    );
    session.answerApproval(request.id, allow: true);
    _check(
      await job.settled is JobSucceeded && cache.existsSync(),
      'approved cache created',
    );
    _check(
      await write('cache/new/ok') && !await write('parent'),
      'only approved leaf is writable',
    );
    config.set(keys.sandboxWriteGrants.global, <String>[]);
    _check(!await write('cache/new/revoked'), 'approved cache revocation');
    config.set(keys.sandboxAgentShell.global, false);
    _check(await repository.confine() is Unconfined, 'disable for next launch');
    config
      ..announce({'unrelated'})
      ..set(keys.sandboxAgentShell.global, true);
    await _network(runner, await next(), NetworkTier.none);
  } finally {
    await session.dispose();
    await repository.dispose();
    await config.dispose();
  }
}

bool _success(ProcessCaptureResult capture, String marker) =>
    capture is ProcessCaptureCompleted &&
    capture.exit is ProcessExited &&
    (capture.exit as ProcessExited).code == 0 &&
    utf8.decode(capture.stdout).contains(marker);

Future<void> _network(
  ProcessRunner runner,
  Sandbox sandbox,
  NetworkTier expected,
) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final subscription = server.listen((client) => client.destroy());
  try {
    final result = await runner.runCaptured(
      '/usr/bin/python3',
      arguments: ['-c', _socketTest, expected.name, server.port.toString()],
      sandbox: sandbox,
    );
    _check(_success(result, 'NETWORK_OK'), 'network $expected');
  } finally {
    await subscription.cancel();
    await server.close();
  }
}

Future<void> _sharedMemory(
  ProcessRunner runner,
  Sandbox sandbox,
  ProcfsMode mode,
) async {
  final marker = Directory('/dev/shm').createTempSync('bestie_');
  try {
    final result = await runner.runCaptured(
      '/usr/bin/python3',
      arguments: ['-c', _sharedMemoryTest, mode.name, marker.path],
      sandbox: sandbox,
    );
    _check(
      _success(result, 'SHM_OK') && marker.listSync().isEmpty,
      'shared memory $mode',
    );
  } finally {
    marker.deleteSync(recursive: true);
  }
}

Future<void> _run(
  ProcessHost host,
  Sandbox sandbox,
  Map<String, String> environment,
  bool terminal,
  String executable,
  List<String> arguments,
  String marker,
) async {
  final spawn = terminal
      ? host.terminal(
          environment: environment,
          sandbox: sandbox,
          executable: executable,
          arguments: arguments,
          launchMode: ShellLaunchMode.raw,
          forwardHostResize: false,
        )
      : host.piped(
          environment: environment,
          sandbox: sandbox,
          executable: executable,
          arguments: arguments,
        );
  final child = (spawn as ProcessSpawnSucceeded).process;
  try {
    final output = utf8.decoder.bind(child.stdout).join();
    final errors = utf8.decoder.bind(child.stderr).join();
    await child.closeStdin();
    final status = await child.exit.timeout(
      const Duration(minutes: 2),
      onTimeout: () async {
        await child.kill(force: true);
        throw TimeoutException('runtime probe');
      },
    );
    final text = await output;
    if (status is! ProcessExited ||
        status.code != 0 ||
        !text.contains(marker)) {
      throw StateError('$status $text ${await errors}');
    }
    stdout.writeln('PASS $executable $marker terminal=$terminal');
  } finally {
    await child.close();
  }
}

Future<void> _signals(
  ProcessHost host,
  Sandbox sandbox,
  Map<String, String> environment,
) async {
  final terminal = host.terminal(
    environment: environment,
    sandbox: sandbox,
    executable: '/bin/sh',
    launchMode: ShellLaunchMode.raw,
    arguments: const ['-c', 'echo READY; read value; stty size; exec sleep 60'],
    forwardHostResize: false,
  );
  final child = (terminal as ProcessSpawnSucceeded).process;
  try {
    final lines = StreamIterator(
      utf8.decoder.bind(child.stdout).transform(const LineSplitter()),
    );
    _check(
      await lines.moveNext() && lines.current == 'READY',
      'terminal ready',
    );
    child
      ..resize(rows: 31, cols: 77)
      ..writeString('\n');
    while (await lines.moveNext() && lines.current.isEmpty) {}
    _check(lines.current == '31 77', 'terminal resize');
    child.writeBytes([3]);
    final status = await child.exit;
    _check(status is ProcessSignaled && status.signal == 2, 'Ctrl-C');
    await lines.cancel();
  } finally {
    await child.close();
  }
  final piped = host.piped(
    environment: environment,
    sandbox: sandbox,
    executable: '/bin/sleep',
    arguments: const ['60'],
  );
  final sleeper = (piped as ProcessSpawnSucceeded).process;
  try {
    _check(await sleeper.kill(force: true), 'cancel during startup');
    final status = await sleeper.exit;
    _check(
      status is ProcessSignaled && status.signal == 9,
      'raw signal status',
    );
  } finally {
    await sleeper.close();
  }
}

const _script = '''
import 'dart:io';
import 'dart:typed_data';
void main(List<String> args) {
  if (File('/proc/self/maps').readAsStringSync().isEmpty) exit(3);
  print('MAPS_OK');
  if (args.isNotEmpty) {
    final inner = Process.runSync(Platform.resolvedExecutable,[Platform.script.toFilePath()]);
    if (inner.exitCode!=0 || !inner.stdout.toString().contains('MAPS_OK')) exit(4);
    print('NESTED_OK');
  }
}
''';

const _sharedMemoryTest = '''
import os, sys
from pathlib import Path
marker = Path(sys.argv[2])
if sys.argv[1] == 'closed':
    try:
        (marker / 'write').touch()
    except PermissionError:
        pass
    else:
        raise RuntimeError('host shared memory writable')
else:
    from concurrent.futures import ProcessPoolExecutor
    from multiprocessing.shared_memory import SharedMemory
    marker.mkdir()
    (marker / 'write').touch()
    stats = os.statvfs('/dev/shm')
    flags = os.ST_NOEXEC | os.ST_NOSUID | os.ST_NODEV
    assert stats.f_flag & flags == flags
    assert stats.f_blocks * stats.f_frsize == 64 * 1024 * 1024
    memory = SharedMemory(create=True, size=1)
    try:
        memory.buf[0] = 42
        with ProcessPoolExecutor(1) as pool:
            result = pool.submit(Path('/dev/shm', memory.name).read_bytes)
            assert result.result(timeout=30) == bytes([42])
    finally:
        memory.close()
        memory.unlink()
print('SHM_OK')
''';

const _socketTest = '''
import errno, socket, sys
from pathlib import Path
tier, port = sys.argv[1:]
resolver = Path('/etc/resolv.conf')
target = resolver.resolve()
if target.is_relative_to('/run'):
    try:
        resolver.read_bytes()
    except PermissionError:
        if tier == 'all': raise
    else:
        if tier != 'all': raise RuntimeError('unexpected resolver grant')
    try:
        list(target.parent.iterdir())
    except PermissionError:
        pass
    else:
        raise RuntimeError('resolver directory exposed')
try:
    listener = socket.socket()
except PermissionError:
    if tier != 'none': raise
else:
    if tier == 'none': raise RuntimeError('unexpected socket')
    listener.bind(('127.0.0.1',0))
    listener.listen(1)
    socket.create_connection(listener.getsockname(), 3).close()
    probe = socket.socket()
    probe.settimeout(3)
    reachable = probe.connect_ex(('127.0.0.1',int(port))) == 0
    if reachable != (tier == 'all'): raise RuntimeError('host loopback')
    if tier == 'local' and socket.socket().connect_ex(('192.0.2.1',80)) != errno.ENETUNREACH:
        raise RuntimeError('unexpected route')
print('NETWORK_OK')
''';

final class _Dispatch implements ToolDispatch {
  @override
  bool get current => true;
  @override
  Future<void> get resumed async {}
}
