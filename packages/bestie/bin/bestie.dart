import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:app_terminal_environment_use_case/app_terminal_environment_use_case.dart';
import 'package:bestie/src/app/acp_host.dart';
import 'package:bestie/src/app/app.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie/src/app/headless_launch.dart';
import 'package:bestie/src/app/input_trace.dart';
import 'package:bestie/src/app/models/app_metadata.dart';
import 'package:bestie/src/app/voice_self_test.dart';
import 'package:bestie_platform_linux/bestie_platform_linux.dart';
import 'package:bestie_platform_macos/bestie_platform_macos.dart';
import 'package:bestie_platform_windows/bestie_platform_windows.dart';
import 'package:bestie_posix/bestie_posix.dart';
import 'package:diagnostics/diagnostics.dart';
import 'package:file/file.dart' show FileSystem;
import 'package:file/local.dart' show LocalFileSystem;
import 'package:io/io.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform/platform.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:posix_dart/posix_dart.dart';
import 'package:process_host/process_host.dart';
import 'package:process_host_posix/process_host_posix.dart';
import 'package:sandbox_windows/sandbox_windows.dart'
    show SandboxAncestorGrant, grantSandboxAncestorsFlag;

/// True in a compiled release bundle (AOT product), false when running from
/// source via `dart run`. Drives bundle-vs-source native-asset resolution.
const kReleaseMode = bool.fromEnvironment('dart.vm.product');

/// Return control to the application so it can close sessions before exit.
final class _BestieTerminal extends StdioBackend {
  _BestieTerminal(this._counts);

  final InputCounts? _counts;
  int status = 0;

  @override
  Stream<List<int>>? get inputStream {
    final input = super.inputStream;
    final counts = _counts;
    if (counts == null) return input;
    return input?.map((bytes) {
      counts.reads++;
      return bytes;
    });
  }

  @override
  void requestExit([int exitCode = 0]) {
    status = exitCode;
  }
}

Future<void> main(List<String> args) async {
  const fileSystem = LocalFileSystem();
  const hostPlatform = LocalPlatform();
  final abi = Abi.current();

  // Helper mode: grant the ancestors and exit without starting the app.
  if (hostPlatform.isWindows && args.firstOrNull == grantSandboxAncestorsFlag) {
    exit(
      SandboxAncestorGrant(
        capabilitySid: SandboxAncestorGrant.derivedCapabilitySid(),
      ).runVerified(args.skip(1).toList()),
    );
  }

  // The platform facade the terminal-env use case orchestrates and the app
  // graph holds. Cheap to build, so it comes up before anything touches disk.
  final platformRepository = composePlatformRepository(
    platform: hostPlatform,
    fileSystem: fileSystem,
    abi: abi,
    bundled: kReleaseMode,
  );
  if (args.firstOrNull == '--voice-self-test') {
    final install = args.length == 2 && args.last == '--install-test-pack';
    if (args.length != 1 && !install) {
      exitCode = ExitCode.usage.code;
      return;
    }
    final app = await AppContext.initialize(
      hostPlatform: hostPlatform,
      fileSystem: fileSystem,
      abi: abi,
      bundled: kReleaseMode,
      platformRepository: platformRepository,
      readOnly: true,
    );
    try {
      await verifyVoice(app, install: install);
      final hasPack = app.downloads.speechPack.pack != null;
      stdout.writeln('Voice self-test passed (models: $hasPack)');
    } finally {
      await app.dispose(leaveSharedModelRunning: true);
    }
    return;
  }
  if (args.firstOrNull == 'acp') {
    final launch = HeadlessLaunch.parse(args.skip(1).toList());
    if (launch is InvalidLaunch) {
      stderr.writeln(launch.message);
      exitCode = ExitCode.usage.code;
      return;
    }
    try {
      await runZoned(
        () async {
          final app = await AppContext.initialize(
            hostPlatform: hostPlatform,
            fileSystem: fileSystem,
            abi: abi,
            bundled: kReleaseMode,
            platformRepository: platformRepository,
            readOnly: true,
          );
          try {
            await app.start();
            final agent = launch as LaunchAgent;
            await serveAcp(
              app,
              agent.model,
              allowUnsandboxedRequests: agent.allowUnsandboxedRequests,
            );
          } finally {
            await app.dispose(leaveSharedModelRunning: true);
          }
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => stderr.writeln(line),
        ),
      );
    } on Object catch (error) {
      stderr.writeln('ACP failed: $error');
      exitCode = ExitCode.software.code;
    }
    // A supervised local server can outlive its launcher while serving others.
    await stdout.flush();
    await stderr.flush();
    exit(exitCode);
  }

  final platform = platformRepository.platform;

  // Foundational logging. Creating the logs dir also creates `~/.bestie`. Both
  // sinks live in `$HOME/.bestie/logs/`, truncated on each run, so a post-crash
  // `tail` always has the last run's output:
  //   - native.log  — fd 2 capture (native panics, FFI asserts), applied by
  //     the terminal-env use case below.
  //   - managed.log — Diagnostics breadcrumbs (sync writes that survive
  //     segfaults / hard exits bypassing dispose chains).
  fileSystem.directory(platform.logsDir).createSync(recursive: true);
  Diagnostics.init(platform.managedLogFile);

  NoctermError.onError = (details) {
    Diagnostics.log('nocterm.error', details.toString().trim());
    NoctermError.dumpErrorToConsole(details);
  };

  // Take over the terminal before the heavy native build, so load-time
  // stderr from native libraries is already redirected into native.log.
  final terminalEnvironmentUseCase =
      AppTerminalEnvironmentUseCase(platformRepository: platformRepository)
        ..activate(
          nativeLogPath: platform.nativeLogFile,
          title: AppMetadata.title,
        );

  final app = await AppContext.initialize(
    hostPlatform: hostPlatform,
    fileSystem: fileSystem,
    abi: abi,
    bundled: kReleaseMode,
    platformRepository: platformRepository,
  );
  final cancelled = Completer<void>();
  final signals =
      [
            ProcessSignal.sigint,
            if (!hostPlatform.isWindows) ProcessSignal.sigterm,
          ]
          .map(
            (signal) => signal.watch().listen((_) {
              if (!cancelled.isCompleted) cancelled.complete();
            }),
          )
          .toList();
  TuiContext? context;
  try {
    context = await TuiContext.open(
      app,
      terminalEnvironmentUseCase,
      cancelled: cancelled.future,
    );
  } finally {
    for (final subscription in signals) {
      await subscription.cancel();
    }
    if (context == null) {
      await app.dispose();
      await terminalEnvironmentUseCase.dispose();
      await terminalEnvironmentUseCase.restore();
    }
  }
  if (context == null) return;
  final activeContext = context;
  _BestieTerminal? terminal;

  final crashLog = File(platform.crashLogFile);
  Object? fatalError;
  int? code;
  try {
    final shellHandle = fileSystem.file(getShellHandlePath());
    final shellMode =
        shellHandle.existsSync() &&
        fileSystem.file(shellHandle.readAsStringSync().trim()).existsSync();
    final counts =
        !shellMode && hostPlatform.environment['BESTIE_TRACE_INPUT'] == '1'
        ? InputCounts()
        : null;
    terminal = shellMode ? null : _BestieTerminal(counts);

    code = await runZonedGuarded<Future<int>>(
      () async {
        await runBestieApp(
          activeContext,
          backend: terminal,
          inputCounts: counts,
        );
        return terminal?.status ?? ExitCode.success.code;
      },
      (error, stack) {
        fatalError = error;
        _recordCrash(crashLog, error, stack);
        TerminalBinding.instance.requestShutdown(ExitCode.software.code);
      },
    );
  } finally {
    try {
      await terminal?.drainOutput();
    } finally {
      terminal?.dispose();
      await context.dispose();
    }
  }

  if (fatalError != null) {
    stdout
      ..writeln('bestie crashed: $fatalError')
      ..writeln('Stack trace: ${crashLog.path}');
  }

  await terminalEnvironmentUseCase.flushThenExit(
    code ?? ExitCode.software.code,
  );
}

/// Builds the platform facade.
OSPlatformRepository composePlatformRepository({
  required Platform platform,
  required FileSystem fileSystem,
  required Abi abi,
  required bool bundled,
}) {
  if (platform.isMacOS) {
    final dataSource = MacOSPlatformDataSource(
      platform: platform,
      fileSystem: fileSystem,
      abi: abi,
      bundled: bundled,
      assets: macOSAppAssets,
    );
    final osPlatform = dataSource.loadPlatform();
    final processHost = PosixProcessHost(
      spawnerBinaryPath: dataSource.resolveSpawnerPath(),
    );
    return OSPlatformRepository(
      platform: osPlatform,
      systemInfoDataSource: MacOSSystemInfoDataSource(),
      clipboardDataSource: MacOSClipboardDataSource(
        runner: ProcessRunner(
          host: processHost,
          environment: platform.environment,
        ),
      ),
      diskSpaceDataSource: MacOSDiskSpaceDataSource(
        reader: MacosStatvfsReader(),
      ),
      terminalEnvironmentDataSource: BestiePosixDataSource(
        platform: osPlatform,
        fdApi: posixFd,
        termios: platformTermiosControl,
        stdoutSink: stdout,
        stdinStream: stdin,
      ),
    );
  } else if (platform.isLinux) {
    final dataSource = LinuxPlatformDataSource(
      platform: platform,
      fileSystem: fileSystem,
      abi: abi,
      bundled: bundled,
      assets: linuxAppAssets,
    );
    final osPlatform = dataSource.loadPlatform();
    final processHost = PosixProcessHost(
      spawnerBinaryPath: dataSource.resolveSpawnerPath(),
    );
    return OSPlatformRepository(
      platform: osPlatform,
      systemInfoDataSource: LinuxSystemInfoDataSource(),
      clipboardDataSource: LinuxClipboardDataSource(
        platform: platform,
        runner: ProcessRunner(
          host: processHost,
          environment: platform.environment,
        ),
      ),
      diskSpaceDataSource: LinuxDiskSpaceDataSource(
        reader: LinuxStatvfsReader(),
      ),
      terminalEnvironmentDataSource: BestiePosixDataSource(
        platform: osPlatform,
        fdApi: posixFd,
        termios: platformTermiosControl,
        stdoutSink: stdout,
        stdinStream: stdin,
      ),
    );
  } else if (platform.isWindows) {
    final dataSource = WindowsPlatformDataSource(
      platform: platform,
      fileSystem: fileSystem,
      abi: abi,
      bundled: bundled,
      assets: windowsAppAssets,
    );
    final osPlatform = dataSource.loadPlatform();
    return OSPlatformRepository(
      platform: osPlatform,
      systemInfoDataSource: WindowsSystemInfoDataSource(),
      clipboardDataSource: WindowsClipboardDataSource(),
      diskSpaceDataSource: WindowsDiskSpaceDataSource(),
      terminalEnvironmentDataSource: WindowsTerminalDataSource(),
    );
  }

  throw UnsupportedError('Unsupported platform: ${platform.operatingSystem}');
}

/// Appends the crash to a durable log.
void _recordCrash(File crashLog, Object error, StackTrace stack) {
  try {
    crashLog
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '--- ${DateTime.now().toIso8601String()}\n$error\n$stack\n',
        mode: FileMode.append,
      );
  } on Object {
    // There is nowhere left to report.
  }
}
