import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:intentions/intentions.dart';
import 'package:path_plus/path_plus.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/src/sandbox_read_policy.dart';

/// The platform-shaped policy a `SandboxSpec` is built from: which system
/// trees a confined program may read and write, whether it reads the home
/// directory and writes the temp directory, and the secrets carved out of
/// that home grant — dotfile credentials and Bestie's own config, which holds
/// the provider API keys.
@model
class SandboxPlatformModel {
  /// Wraps the [systemReadRoots] and [systemWriteRoots], whether the model
  /// [includesHome] and [includesTemp], and the home-relative
  /// [secretHomePaths].
  const SandboxPlatformModel({
    required this.systemReadRoots,
    required this.systemWriteRoots,
    required this.includesHome,
    required this.includesTemp,
    required this.secretHomePaths,
  });

  const SandboxPlatformModel._posix(this.systemReadRoots)
    : systemWriteRoots = const ['/tmp'],
      includesHome = true,
      includesTemp = true,
      secretHomePaths = const [
        '.ssh',
        '.aws',
        '.gnupg',
        '.config/gh',
        '.bestie/bestie.json',
      ];

  /// System trees and the private temporary directories on macOS.
  static const posix = SandboxPlatformModel._posix(macOSSystemReadRoots);

  /// Include dynamic loaders on systems with a separate library tree.
  static const linux = SandboxPlatformModel._posix(linuxSystemReadRoots);

  /// Windows: system trees are already readable via `ALL APPLICATION PACKAGES`,
  /// so none are listed. Home is a broad read root carved of the same secrets
  /// as POSIX plus the Windows credential stores. The broad grant is applied
  /// once to a shared capability, not per launch (see
  /// `SandboxRepositoryForWindows`). Temp needs no grant: an AppContainer
  /// owns a temp folder of its own, and the Windows backend points the
  /// child's `TEMP` at it rather than opening the user's.
  static const windows = SandboxPlatformModel(
    systemReadRoots: [],
    systemWriteRoots: [],
    includesHome: true,
    includesTemp: false,
    secretHomePaths: [
      '.ssh',
      '.aws',
      '.gnupg',
      '.config/gh',
      '.bestie/bestie.json',
      '.azure',
      'AppData/Roaming/gcloud',
      'AppData/Roaming/Microsoft/Credentials',
      'AppData/Local/Microsoft/Credentials',
    ],
  );

  /// System trees granted read directly.
  final List<String> systemReadRoots;

  /// System trees granted write, beyond the workspace.
  final List<String> systemWriteRoots;

  /// Whether the home directory is a readable root.
  final bool includesHome;

  /// Whether the process's temp directory is a writable root.
  final bool includesTemp;

  /// Home-relative secrets carved out of the home read grant, written with
  /// `/`.
  final List<String> secretHomePaths;

  /// The home directory as a readable root, or empty when home is not granted.
  List<String> homeReadRoots(UserPaths paths) =>
      includesHome ? [paths.homeDir] : const [];

  /// The temp directory as a writable root, or empty when temp is not granted.
  List<String> tempWriteRoots(String tempDir) =>
      includesTemp ? [tempDir] : const [];

  /// The concrete secret paths to deny under the user's home.
  List<String> deniedReadsFor(UserPaths paths) => [
    for (final secret in secretHomePaths) paths.underHome(secret),
  ];

  SandboxReadPolicy sharedReads(UserPaths paths, List<String> programRoots) =>
      SandboxReadPolicy(
        readRoots: [
          ...systemReadRoots,
          ...homeReadRoots(paths),
          ...programRoots,
        ],
        holes: deniedReadsFor(paths),
        policyVersion: 1,
      );

  /// The initial policy before any user-approved additions.
  SandboxSpec baseline({
    required OSPlatform platform,
    required String workspaceRoot,
    required List<String> programRoots,
    required NetworkTier network,
  }) {
    final reads = sharedReads(platform.paths, programRoots);
    return SandboxSpec(
      workspaceRoot: workspaceRoot,
      writableRoots: [
        workspaceRoot,
        ...systemWriteRoots,
        ...tempWriteRoots(platform.tempDir),
      ],
      readableRoots: [...reads.readRoots, workspaceRoot],
      deniedReads: reads.holes,
      network: network,
    );
  }
}
