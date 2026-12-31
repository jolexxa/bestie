import 'dart:ffi';
import 'dart:io' show stdin, stdout;

import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/assets/app_assets.dart';
import 'package:bestie_platform_linux/bestie_platform_linux.dart';
import 'package:bestie_platform_macos/bestie_platform_macos.dart';
import 'package:bestie_platform_windows/bestie_platform_windows.dart';
import 'package:bestie_posix/bestie_posix.dart';
import 'package:file/file.dart' show FileSystem;
import 'package:platform/platform.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:posix_dart/posix_dart.dart';
import 'package:process_host/process_host.dart';
import 'package:process_host_posix/process_host_posix.dart';

Future<AppContext> openHeadlessApp({
  required Platform hostPlatform,
  required FileSystem fileSystem,
  required bool bundled,
}) => AppContext.initialize(
  hostPlatform: hostPlatform,
  fileSystem: fileSystem,
  abi: Abi.current(),
  bundled: bundled,
  platformRepository: composePlatformRepository(
    platform: hostPlatform,
    fileSystem: fileSystem,
    abi: Abi.current(),
    bundled: bundled,
  ),
  readOnly: true,
);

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
