import 'dart:async';
import 'dart:ffi';
import 'dart:io' hide Platform;

import 'package:agent_repository/agent_repository.dart';
import 'package:app_terminal_environment_use_case/app_terminal_environment_use_case.dart';
import 'package:bestie/src/app/app.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/models/app_metadata.dart';
import 'package:bestie/src/app/platform_composition.dart';
import 'package:bestie/src/commands/chat/chat_terminal.dart';
import 'package:diagnostics/diagnostics.dart';
import 'package:file/file.dart' show FileSystem;
import 'package:io/io.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform/platform.dart';

Future<void> runChat({
  required FileSystem fileSystem,
  required Platform hostPlatform,
  required bool bundled,
}) async {
  final platformRepository = composePlatformRepository(
    platform: hostPlatform,
    fileSystem: fileSystem,
    abi: Abi.current(),
    bundled: bundled,
  );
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
  final terminalEnvironmentUseCase = AppTerminalEnvironmentUseCase(
    platformRepository: platformRepository,
  );
  final signals = <ProcessSignal, StreamSubscription<ProcessSignal>>{};
  AppContext? app;
  TuiContext? context;
  try {
    terminalEnvironmentUseCase.activate(
      nativeLogPath: platform.nativeLogFile,
      title: AppMetadata.title,
    );
    app = await AppContext.initialize(
      hostPlatform: hostPlatform,
      fileSystem: fileSystem,
      abi: Abi.current(),
      bundled: bundled,
      platformRepository: platformRepository,
    );
    final cancelled = Completer<void>();
    for (final signal in [
      ProcessSignal.sigint,
      if (!hostPlatform.isWindows) ProcessSignal.sigterm,
    ]) {
      signals[signal] = signal.watch().listen((_) {
        if (!cancelled.isCompleted) cancelled.complete();
      });
    }
    context = await TuiContext.open(
      app,
      terminalEnvironmentUseCase,
      cancelled: cancelled.future,
    );
  } finally {
    await releaseResources({
      for (final signal in signals.entries)
        'startup ${signal.key}': signal.value.cancel,
    });
    if (context == null) {
      await TuiContext.releaseApplication(app, terminalEnvironmentUseCase);
    }
  }
  if (context == null) return;
  final activeContext = context;
  ChatTerminal? terminal;

  final crashLog = File(platform.crashLogFile);
  Object? fatalError;
  int? code;
  try {
    final shellHandle = fileSystem.file(getShellHandlePath());
    final shellMode =
        shellHandle.existsSync() &&
        fileSystem.file(shellHandle.readAsStringSync().trim()).existsSync();
    terminal = shellMode ? null : ChatTerminal(StdioBackend());

    code = await runZonedGuarded<Future<int>>(
      () async {
        await runBestieApp(
          activeContext,
          backend: terminal,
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
    await releaseResources({
      if (terminal != null) ...{
        'terminal output': terminal.drainOutput,
        'terminal backend': terminal.dispose,
      },
    });
    final shutdown = await context.dispose();
    if (shutdown is RuntimeBindingFailed &&
        await context.dispose() is RuntimeBindingFailed) {
      stderr.writeln('Agent release failed: ${shutdown.reason.name}.');
      code = ExitCode.software.code;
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
