@Tags(['integration'])
@TestOn('windows')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:bestie/src/app/prompts/sandbox_notification.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:config_repository/testing.dart';
import 'package:file/local.dart';
import 'package:path/path.dart' as p;
import 'package:process_host/process_host.dart';
import 'package:process_host_windows/process_host_windows.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:test/test.dart';
import 'package:win32_dart/win32_dart.dart';

void main() {
  late Directory root;
  late Directory home;
  late Directory workspace;
  late FakeConfigRepository config;
  late SandboxUseCase session;
  final keys = SandboxConfigKeys.defaults();
  const model = SandboxPlatformModel.windows;

  Future<SandboxUseCase> open() async {
    final platform = WindowsPlatform(
      architecture: OSArchitecture.windowsX64,
      homeDir: home.path,
      workingDirectory: workspace.path,
      tempDir: root.path,
      bestieDir: '',
      configFile: '',
      conversationsDir: '',
      curlLibraryPath: '',
      caCertPath: '',
      creditsPath: '',
      serverExecutable: const ProgramCommand(executable: ''),
    );
    const fs = LocalFileSystem();
    final store = SandboxGrantStore(
      file: p.join(root.path, 'grants.json'),
      fileSystem: fs,
    );
    final read =
        Capabilities(win32).sidFor('bestie.test.${p.basename(root.path)}')
            as SidSucceeded;
    final String sid;
    try {
      sid = read.sid.asString()!;
    } finally {
      read.sid.close();
    }
    final worker = await Win32SandboxWorker.spawn();
    final repository = SandboxRepositoryForWindows(
      sandboxBackend: SandboxWindows(
        (worker as SandboxWorkerCreateSucceeded).worker,
        bestieReadCapabilitySid: sid,
      ),
      store: store,
      locks: SandboxLocks(fs.file('${store.file}.lock')),
      bestieReadCapabilitySid: sid,
      readPolicy: model.sharedReads(platform.paths, const []),
      targets: const SandboxTargets(windowsFileIdentity),
    );
    return SandboxUseCase(
      approvals: ApprovalRepository(),
      sandboxes: repository,
      config: config,
      configKeys: keys,
      sandboxModel: model,
    )..setupSandbox(platform: platform, programRoots: const []);
  }

  Future<void> close() async {
    await session.dispose();
    expect(await session.sandboxes.dispose(), isA<PolicyApplied>());
  }

  setUp(() async {
    root = Directory.systemTemp.createTempSync('bestie_');
    addTearDown(() => root.deleteSync(recursive: true));
    home = root.createTempSync('home_');
    workspace = home.createTempSync('work space_');
    config = FakeConfigRepository()
      ..set(keys.sandboxNetworkTier.global, NetworkTier.none);
    addTearDown(config.dispose);
    session = await open();
    addTearDown(close);
    expect(await session.startup, isA<SandboxAwaitingInitialization>());
  });

  Future<ProcessCaptureCompleted> run(String command) async {
    final decision = await session.sandboxes.confine();
    if (decision is ConfinementRefused) fail(decision.reason);
    final runner = ProcessRunner(
      host: WindowsProcessHost(conptyLibraryPath: ''),
      environment: Platform.environment,
    );
    File(p.join(workspace.path, 'probe.cmd')).writeAsStringSync(
      '@echo off\r\n$command\r\n',
    );
    final result = await runner.runCaptured(
      r'C:\Windows\System32\cmd.exe',
      arguments: const ['/d', '/c', 'probe.cmd'],
      sandbox: (decision as Confined).sandbox,
    );
    if (result is ProcessCaptureNotStarted) fail('${result.failure}');
    return result as ProcessCaptureCompleted;
  }

  test(
    'skip, retry and disable during setup affect the next command',
    () async {
      String notice() => sandboxNotification(session.readiness.value);
      expect(notice(), contains('approve one-time'));
      expect(await session.sandboxes.confine(), isA<ConfinementRefused>());
      session.answerSetup(SandboxSetupAction.skip);
      expect(notice(), contains('skipped'));
      expect(await session.sandboxes.confine(), isA<ConfinementRefused>());
      session.answerSetup(SandboxSetupAction.initialize);
      expect(notice(), contains('in progress'));
      expect(await session.sandboxes.confine(), isA<ConfinementRefused>());
      config.set(keys.sandboxAgentShell.global, false);
      expect(notice(), contains('disabled'));
      expect(await session.sandboxes.confine(), isA<Unconfined>());
      config.set(keys.sandboxAgentShell.global, true);
      expect(await session.startup, isA<SandboxReady>());
      expect(notice(), contains('sandbox is ready'));
      expect((await run('echo ok>inside.txt')).exit, const ProcessExited(0));
      expect(File(p.join(workspace.path, 'inside.txt')).existsSync(), isTrue);
    },
  );

  test(
    'a prepared home reopens without consent and reset asks again',
    () async {
      session.answerSetup(SandboxSetupAction.initialize);
      expect(await session.startup, isA<SandboxReady>());
      await close();
      session = await open();
      expect(await session.startup, isA<SandboxReady>());
      expect(await session.reset(), isA<PolicyApplied>());
      expect(await session.startup, isA<SandboxAwaitingInitialization>());
      expect(await session.sandboxes.confine(), isA<ConfinementRefused>());
    },
  );

  test(
    'the setup helper grants only attributes on the selected folder',
    () {
      final parent = home.createTempSync('parent_');
      final child = parent.createTempSync('child_');
      final result =
          Capabilities(win32).sidFor(
                'bestie.test.${p.basename(parent.path)}',
              )
              as SidSucceeded;
      addTearDown(result.sid.close);
      final helper = SandboxAncestorGrant(capabilitySid: result.sid.asString());
      expect(helper.run([parent.path]), SandboxAncestorGrant.applied);

      DaclInspection inspect(Directory directory) => Dacls(win32).holds(
        path: directory.path,
        trustee: result.sid,
        rights: fileReadAttributes,
        inheritance: NO_INHERITANCE,
        exact: true,
      );

      expect(inspect(parent), isA<DaclHeld>());
      expect(inspect(child), isA<DaclMissing>());
    },
  );

  test(
    'workspace files and directories can be enumerated after setup',
    () async {
      File(p.join(workspace.path, 'project.txt')).createSync();
      Directory(p.join(workspace.path, 'source files')).createSync();
      session.answerSetup(SandboxSetupAction.initialize);
      expect(await session.startup, isA<SandboxReady>());
      final result = await run(
        'for %%F in (*.txt) do echo %%F\r\n'
        'for /d %%D in (*) do echo %%D',
      );
      expect(result.exit, const ProcessExited(0));
      expect(
        String.fromCharCodes(result.stdout).trim().split(RegExp(r'\r?\n')),
        ['project.txt', 'source files'],
      );
    },
  );

  test(
    'home reads exclude secrets and write changes apply immediately',
    () async {
      final public = File(p.join(home.path, 'notes.txt'))
        ..writeAsStringSync('visible');
      final secret = File(p.join(home.path, '.ssh', 'key'))
        ..createSync(recursive: true)
        ..writeAsStringSync('private');
      final extra = home.createTempSync('extra_');
      session.answerSetup(SandboxSetupAction.initialize);
      expect(await session.startup, isA<SandboxReady>());
      final ordinary = await run('type "${public.path}"');
      expect(String.fromCharCodes(ordinary.stdout), contains('visible'));
      final protected = await run('type "${secret.path}"');
      expect(protected.exit, const ProcessExited(1));
      expect(protected.stdout, isEmpty);

      Future<void> write(String name, {required bool allowed}) async {
        final file = File(p.join(extra.path, name));
        final result = await run('echo ok>"${file.path}"');
        expect(result.exit, ProcessExited(allowed ? 0 : 1));
        expect(file.existsSync(), allowed);
      }

      await write('before', allowed: false);
      config.set(keys.sandboxWriteGrants.global, [extra.path]);
      await write('during', allowed: true);
      config.set(keys.sandboxWriteGrants.global, <String>[]);
      await write('after', allowed: false);
    },
  );
}
