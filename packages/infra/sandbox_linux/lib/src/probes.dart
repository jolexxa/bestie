import 'dart:io';

import 'package:file/file.dart';
import 'package:process/process.dart';
import 'package:sandbox/sandbox.dart';

/// The kernel confinement capabilities the Linux adapter branches on. Injected
/// so acquisition is testable without a real kernel.
abstract interface class KernelProbe {
  /// Whether Landlock is active and an unprivileged ruleset will apply. When it
  /// is not, the adapter reports the sandbox unavailable.
  Future<bool> landlockAvailable();

  /// Runs the actual helper as this user, before committing to a mode.
  Future<ProbeResult> check(ProcfsMode mode, NetworkTier tier);
}

/// Result of a throwaway native confinement attempt.
sealed class ProbeResult {
  const ProbeResult();
}

/// The kernel accepted the requested configuration.
final class Supported extends ProbeResult {
  /// The check succeeded.
  const Supported();
}

/// The host restricts this namespace or mount feature.
final class Unsupported extends ProbeResult {
  /// The kernel refused the requested feature.
  const Unsupported();
}

/// A failed safety check must never trigger an unconfined retry.
final class ProbeFailed extends ProbeResult {
  /// Report an unexpected probe failure.
  const ProbeFailed(this.reason);

  /// Diagnostic returned to the caller.
  final String reason;
}

/// Uses the same executable and namespace setup as a confined launch.
class RealKernelProbe implements KernelProbe {
  /// Probes through [fileSystem] and the resolved native helper.
  RealKernelProbe({
    required FileSystem fileSystem,
    required this.spawnerBinaryPath,
    ProcessManager processes = const LocalProcessManager(),
  }) : _fs = fileSystem,
       _processes = processes;

  final ProcessManager _processes;

  /// Absolute path supplied by the platform.
  final String spawnerBinaryPath;
  final FileSystem _fs;
  bool? _landlock;

  @override
  Future<bool> landlockAvailable() async => _landlock ??= _checkLandlock();

  // Landlock needs no privilege to apply once it is in the active LSM list, so
  // its presence there is a sound availability check.
  bool _checkLandlock() {
    try {
      final lsm = _fs.file('/sys/kernel/security/lsm');
      return lsm.existsSync() &&
          lsm.readAsStringSync().trim().split(',').contains('landlock');
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<ProbeResult> check(ProcfsMode mode, NetworkTier tier) async {
    try {
      final child = await _processes.start([
        spawnerBinaryPath,
        'probe-linux',
        mode.name,
        tier.name,
      ]);
      final drained = Future.wait<void>([
        child.stdout.drain<void>(),
        child.stderr.drain<void>(),
      ]);
      final code = await child.exitCode
          .then((status) async {
            await drained;
            return status;
          })
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () {
              child.kill(ProcessSignal.sigkill);
              return -1;
            },
          );
      return switch (code) {
        0 => const Supported(),
        77 => const Unsupported(),
        _ => ProbeFailed('Linux sandbox probe failed (exit $code).'),
      };
    } on ProcessException catch (error) {
      return ProbeFailed(
        'Cannot start the Linux sandbox probe: ${error.message}',
      );
    }
  }
}
