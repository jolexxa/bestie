@Tags(['integration'])
@TestOn('windows')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';
import 'dart:isolate';

import 'package:agent_repository/agent_repository.dart';
import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie/src/app/prompts/sandbox_notification.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:file/local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:process_host/process_host.dart';
import 'package:process_host_windows/process_host_windows.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:shell_history_store/shell_history_store.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';
import 'package:win32_dart/test_support.dart';
import 'package:win32_dart/win32_dart.dart';

class _Primary extends Mock implements AgentSession {}

class _Transcript extends Mock implements AgentTranscript {}

String describe(JobOutcome outcome) => switch (outcome) {
  JobSucceeded(:final content) => content,
  JobFailed(:final message, :final content) => '$message\n$content',
};

void main() {
  late ApprovalRepository approvals;
  late Directory root;
  late Directory home;
  late Directory workspace;
  late Directory tools;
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
      readPolicy: model.sharedReads(platform.paths, [tools.path]),
      targets: const SandboxTargets(windowsFileIdentity),
    );
    return SandboxUseCase(
      approvals: approvals,
      sandboxes: repository,
      config: config,
      configKeys: keys,
      sandboxModel: model,
    )..setupSandbox(platform: platform, programRoots: [tools.path]);
  }

  Future<void> close() async {
    await session.dispose();
    expect(await session.sandboxes.dispose(), isA<PolicyApplied>());
  }

  setUp(() async {
    // Windows can expose the temporary directory through an 8.3 alias.
    root = Directory(
      Directory.systemTemp.createTempSync('bestie_').resolveSymbolicLinksSync(),
    );
    addTearDown(() => root.deleteSync(recursive: true));
    home = root.createTempSync('home_');
    tools = root.createTempSync('shell bin ');
    workspace = home.createTempSync('work space_');
    config = FakeConfigRepository()
      ..set(keys.sandboxNetworkTier.global, NetworkTier.none);
    addTearDown(config.dispose);
    approvals = ApprovalRepository();
    addTearDown(approvals.dispose);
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
    'Brush confines peers while running one approved Dart script',
    () async {
      final lib = await Isolate.resolvePackageUri(Uri.parse('package:bestie/'));
      final bin = AppAssetResolver(
        bundled: false,
        fileSystem: const LocalFileSystem(),
        executableDir: '',
        repoRoot: lib!.resolve('../../../').toFilePath(),
        platformDir: 'windows',
        archDir: 'x64',
      ).resolve(windowsAppAssets.shared.shellBin);
      const executables = ShellExecutables.windows;
      final brush = File(p.join(bin, executables.brushName));
      expect(brush.existsSync(), isTrue, reason: 'Run melos run build:brush');
      final program = brush.copySync(p.join(tools.path, executables.brushName));

      session.answerSetup(SandboxSetupAction.initialize);
      expect(await session.startup, isA<SandboxReady>());
      final console = await const RepoConsoleHostLocator().locate();
      expect(console, isNotNull);
      final primary = _Primary();
      final transcript = _Transcript();
      when(() => primary.transcript).thenReturn(transcript);
      when(() => primary.stream).thenAnswer((_) => const Stream.empty());
      when(() => transcript.conversationId).thenReturn('chat');
      when(() => transcript.transcript).thenReturn(
        Transcript(
          id: TranscriptId.v7(),
          revision: 1,
          entries: const [],
        ),
      );
      final shells = ShellRepository(
        host: ProcessHostTerminalHost(
          WindowsProcessHost(conptyLibraryPath: console!),
        ),
        history: ShellHistoryStore(fileSystem: const LocalFileSystem()),
      );
      addTearDown(shells.dispose);
      final shell = ShellUseCase(
        repository: shells,
        config: config,
        approvals: approvals,
        allowUnsandboxedRequests: true,
        sandboxes: session.sandboxes,
        configKeys: ShellConfigKeys.defaults(
          inspectorHistory: ToolsConfigKeys.defaults().inspectorHistory,
        ),
        primary: primary,
        layout: ConversationLayout(
          conversationsDir: root.path,
          path: p.windows,
        ),
        environment: ShellEnvironment(
          workingDirectory: workspace.path,
          homeDir: home.path,
          hostEnvironment: Platform.environment,
          userland: ShellUserland(
            binDir: tools.path,
            shellPath: program.path,
            executables: executables,
          ),
        ),
      );
      addTearDown(shell.dispose);
      final marker = File(p.join(root.path, 'outside.txt'));
      File(p.join(workspace.path, 'one.dart')).writeAsStringSync(
        "import 'dart:io'; void main() { "
        "File(r'${marker.path}').writeAsStringSync('ok'); }",
      );
      final dart = Platform.resolvedExecutable.replaceAll(r'\', '/');
      final command = "'$dart' one.dart";
      final launch = shell.prepare(
        ToolCallInvocation(
          conversationId: 'chat',
          agentId: primaryAgentSessionId,
          callId: 'outside',
          toolName: bashName,
          outputPath: p.join(root.path, 'history'),
          maxOutputChars: 2048,
          arguments: {
            'command': command,
            'reason': 'runtime',
            'unsandboxed': true,
          },
        ),
      )!;
      final pending = launch.authorize();
      final request = session.pendingApproval.value! as CommandApproval;
      expect(request.command, command);
      expect(marker.existsSync(), isFalse);
      session.answerApproval(request.id, allow: true);
      expect(await pending, isNull);
      final job = await launch.launch();
      final other = File(p.join(root.path, 'denied.txt'));
      final peer = await shell.respond(
        ToolCallInvocation(
          conversationId: 'chat',
          agentId: primaryAgentSessionId,
          callId: 'peer',
          toolName: bashName,
          outputPath: p.join(root.path, 'peer-history'),
          maxOutputChars: 2048,
          arguments: {
            'command':
                "pwd; echo ok > inside.txt && echo bad > '${other.path}'",
          },
        ),
      );
      final approved = await job.settled;
      expect(approved, isA<JobSucceeded>(), reason: describe(approved));
      final confined = await peer.settled;
      expect(confined, isA<JobFailed>(), reason: describe(confined));
      final inside = File(p.join(workspace.path, 'inside.txt'));
      expect(inside.existsSync(), isTrue, reason: describe(confined));
      expect(
        inside.readAsStringSync().trim(),
        'ok',
      );
      expect(other.existsSync(), isFalse);
      expect(marker.readAsStringSync(), 'ok');
      expect(await (await launch.launch()).settled, isA<JobFailed>());
      expect(await session.sandboxes.confine(), isA<Confined>());
    },
  );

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
    'a prepared home reopens and palette reset succeeds before new consent',
    () async {
      session.answerSetup(SandboxSetupAction.initialize);
      expect(await session.startup, isA<SandboxReady>());
      await close();
      session = await open();
      expect(await session.startup, isA<SandboxReady>());
      final reset = session.commands.singleWhere(
        (c) => c.id == 'sandbox.reset',
      );
      final flow = reset.body as CommandFlow;
      expect(await flow.invoke(const Answers.empty()), isA<CommandRan>());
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
      final id = windowsFileIdentity(parent.path)!;
      expect(
        helper.runVerified(['add', parent.path, 'wrong']),
        SandboxAncestorGrant.failed,
      );
      expect(
        helper.runVerified(['add', parent.path, id]),
        SandboxAncestorGrant.applied,
      );

      DaclInspection inspect(Directory directory) => Dacls(win32).holds(
        path: directory.path,
        trustee: result.sid,
        rights: fileReadAttributes,
        inheritance: NO_INHERITANCE,
        exact: true,
      );

      expect(inspect(parent), isA<DaclHeld>());
      expect(inspect(child), isA<DaclMissing>());
      expect(
        helper.runVerified(['remove', parent.path, id]),
        SandboxAncestorGrant.applied,
      );
      expect(inspect(parent), isA<DaclMissing>());
      expect(
        helper.runVerified(['remove', parent.path, id]),
        SandboxAncestorGrant.applied,
      );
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
        final plan = session.sandboxes.plan as SandboxPlanned;
        expect(
          plan.spec.writableRoots,
          allowed ? contains(extra.path) : isNot(contains(extra.path)),
        );
        final file = File(p.join(extra.path, name));
        final result = await run('echo ok>"${file.path}"');
        expect(
          result.exit,
          ProcessExited(allowed ? 0 : 1),
          reason: String.fromCharCodes(result.stderr),
        );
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
