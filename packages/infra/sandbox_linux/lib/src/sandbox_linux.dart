import 'dart:typed_data';

import 'package:file/file.dart';
import 'package:process_host/process_host.dart';
import 'package:process_host_posix/process_host_posix.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_linux/src/probes.dart';

/// Linux confinement: lowers a [SandboxSpec] to a Landlock grant program the
/// forked child applies via `bestie_guard` before `exec`. Landlock has no
/// native deny, so reads are confined by enumeration (see
/// [EnumeratedDenyLowering]).
class SandboxLinux implements SandboxBackend {
  /// Confines through [fileSystem]. The [kernelProbe] is injectable so
  /// acquisition is testable without a real kernel.
  SandboxLinux({
    required FileSystem fileSystem,
    required KernelProbe kernelProbe,
  }) : _compiler = LoweringCompiler(
         const EnumeratedDenyLowering(),
         fileSystem,
       ),
       _kernel = kernelProbe;

  final LoweringCompiler _compiler;
  final KernelProbe _kernel;
  Future<ProbeResult>? _private;
  Future<ProbeResult>? _local;

  @override
  Future<SandboxAcquisition> acquire(SandboxSpec spec) async {
    if (!await _kernel.landlockAvailable()) {
      return const SandboxUnavailable(
        'Landlock is not active on this kernel; confinement is unavailable.',
      );
    }

    final runtime = await (_private ??= _kernel.check(
      ProcfsMode.private,
      NetworkTier.all,
    ));
    if (runtime case ProbeFailed(:final reason)) return SandboxRefused(reason);
    final mode = runtime is Supported ? ProcfsMode.private : ProcfsMode.closed;

    NetworkEnforcement network = NetworkConfined(spec.network);
    if (spec.network == NetworkTier.local) {
      final loopback = await (_local ??= _kernel.check(
        mode,
        NetworkTier.local,
      ));
      if (loopback case ProbeFailed(:final reason)) {
        return SandboxRefused(reason);
      }
      if (loopback is Unsupported) {
        network = const NetworkIneligibleForConfinement(
          NetworkTier.local,
          'unprivileged user+network namespaces are unavailable on this host',
        );
      }
    }

    switch (_compiler.compile(spec)) {
      case LoweringSucceeded(:final policy, :final report):
        final enforcement = SandboxEnforcement(
          enforced: const {
            SandboxCapability.filesystemRead,
            SandboxCapability.filesystemWrite,
          },
          readableRoots: report.readableRoots,
          readableFiles: report.readableFiles,
          writableRoots: report.writableRoots,
          deniedReads: report.deniedReads,
          network: network,
          procfs: mode,
          backend: 'landlock',
        );
        final tier = network is NetworkIneligibleForConfinement
            ? NetworkTier.none
            : spec.network;
        return SandboxAcquired(
          _ConfinedLinuxSandbox(
            confineProgram: encodeWire(policy, tier, procfs: mode),
            enforcement: enforcement,
          ),
          enforcement,
        );
    }
  }

  /// Nothing is provisioned outside the child, so there is nothing to release.
  @override
  Future<void> release(Sandbox sandbox) async {}

  /// Nothing backend-wide is held, so there is nothing to dispose.
  @override
  Future<void> dispose() async {}
}

/// A Linux [Sandbox] carrying its lowered grant program and what it enforces.
class _ConfinedLinuxSandbox implements PosixSandbox, SandboxRuntimeDiagnostics {
  const _ConfinedLinuxSandbox({
    required this.confineProgram,
    required this.enforcement,
  });

  @override
  final Uint8List confineProgram;

  @override
  final SandboxEnforcement enforcement;

  @override
  String? runtimeHint(String output) {
    if (enforcement.procfs != ProcfsMode.closed) return null;
    final text = output.toLowerCase();
    if (text.contains('failed to retrieve stack bounds') ||
        (text.contains('/proc/') &&
            (text.contains('permission denied') ||
                text.contains('operation not permitted') ||
                text.contains('eacces')))) {
      return 'This runtime may need process information. This Linux host '
          'cannot provide a private /proc, so the sandbox keeps host /proc '
          'closed. Use a host that permits unprivileged namespaces.';
    }
    return null;
  }
}
