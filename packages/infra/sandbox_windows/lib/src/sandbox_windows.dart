import 'dart:io' show Platform;

import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:process_host/process_host.dart';
import 'package:process_host_windows/process_host_windows.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_windows/src/provision_protocol.dart';
import 'package:sandbox_windows/src/sandbox_worker.dart';
import 'package:win32_dart/win32_dart.dart'
    show
        Capabilities,
        ProcessJob,
        SidSucceeded,
        capabilityInternetClientSid,
        win32;

/// Windows confinement, via an AppContainer profile and the ACLs that grant it.
class SandboxWindows implements SandboxBackend {
  /// Confines through [worker] and [fileSystem]. [bestieReadCapabilitySid],
  /// when set, is attached to every child so it reads whatever the shared
  /// read grant covers. [systemRoots] are the trees already readable via
  /// `ALL APPLICATION PACKAGES` (System32, Program Files) — grants there are
  /// skipped, since re-ACLing a system directory is redundant and needs admin.
  SandboxWindows(
    SandboxWorker worker, {
    String? bestieReadCapabilitySid,
    this.parentSid,
    String? helperExecutable,
    List<String> helperArguments = const [],
    FileSystem fileSystem = const LocalFileSystem(),
    List<String>? systemRoots,
    Capabilities? capabilities,
    ProcessJob? Function(String) createJob = ProcessJob.create,
  }) : _capabilities = capabilities,
       _createJob = createJob,
       _worker = worker,
       _bestieReadCapabilitySid = bestieReadCapabilitySid,
       _helperExecutable = helperExecutable,
       _helperArguments = helperArguments,
       _fs = fileSystem,
       _systemRoots = systemRoots ?? _defaultSystemRoots(),
       _compiler = LoweringCompiler(const NativeDenyLowering(), fileSystem);

  final Capabilities? _capabilities;
  final ProcessJob? Function(String) _createJob;
  final FileSystem _fs;
  final String? _bestieReadCapabilitySid;

  /// Dedicated SID for optional parent attributes.
  final String? parentSid;

  final String? _helperExecutable;

  final List<String> _helperArguments;
  final List<String> _systemRoots;
  final LoweringCompiler _compiler;
  final SandboxWorker _worker;

  /// The trees every AppContainer can already list.
  List<String> get systemRoots => _systemRoots;

  final _jobs = <String, ProcessJob>{};

  /// Derives an opaque trustee before recording any persistent changes.
  String? capabilitySid(String name) {
    final result = (_capabilities ?? Capabilities(win32)).sidFor(name);
    if (result is! SidSucceeded) return null;
    try {
      return result.sid.asString();
    } finally {
      result.sid.close();
    }
  }

  /// Creates a process tree owner for a new immutable launch policy.
  bool openJob(String name) {
    if (_jobs.containsKey(name)) return false;
    final job = _createJob(name);
    if (job == null) return false;
    _jobs[name] = job;
    return true;
  }

  /// Retires an unused generation, or stops its whole tree on teardown.
  bool retireJob(String name, {required bool force}) {
    final job = _jobs[name];
    if (job == null) return true;
    if (!force && !job.idle) return false;
    _jobs.remove(name);
    job.close();
    return true;
  }

  @override
  Future<SandboxAcquisition> acquire(
    SandboxSpec spec, {
    ProvisionPlan? plan,
  }) async {
    if (plan == null) return const SandboxRefused('missing Windows session');
    for (final root in spec.writableRoots) {
      if (!_present(root) || _coveredBySystem(root)) {
        return SandboxRefused('Cannot grant writes under $root');
      }
    }
    final report = switch (_compiler.compile(spec)) {
      LoweringSucceeded(:final report) => report,
    };

    final writes = plan.grants
        .where((g) => g.access == WindowsAccess.modifyTree)
        .map((g) => g.path)
        .toSet();
    final expected = report.writableRoots;
    bool matchesReads(WindowsAccess access, Iterable<String> paths) {
      final actual = plan.grants
          .where((g) => g.access == access)
          .map((g) => g.path)
          .toSet();
      return actual.length == paths.length && paths.every(actual.contains);
    }

    if (plan.network != spec.network ||
        !matchesReads(WindowsAccess.readFile, spec.fileGrants.keys) ||
        !matchesReads(WindowsAccess.readTree, spec.directoryGrants.keys) ||
        writes.any((path) => !report.writableRoots.contains(path)) ||
        expected.any(
          (path) => !writes.contains(path) && !_isAlias(path, writes),
        ) ||
        plan.grants.any(
          (grant) =>
              _coveredBySystem(grant.path) ||
              _fs.typeSync(grant.path) !=
                  (grant.access == WindowsAccess.readFile
                      ? FileSystemEntityType.file
                      : FileSystemEntityType.directory),
        )) {
      return const SandboxRefused('invalid Windows grant');
    }
    final response = await _worker.send(ApplyPlan(plan));
    switch (response) {
      case ProvisionApplied(
        :final containerSid,
        :final tempDir,
        :final network,
      ):
        final enforcement = SandboxEnforcement(
          enforced: const {
            SandboxCapability.filesystemRead,
            SandboxCapability.filesystemWrite,
          },
          readableRoots: report.readableRoots,
          readableFiles: report.readableFiles,
          writableRoots: [...report.writableRoots, tempDir],
          deniedReads: report.deniedReads,
          network: network,
          backend: 'AppContainer',
        );
        return SandboxAcquired(
          _ConfinedWindowsSandbox(
            containerSid: containerSid,
            jobName: plan.jobName,
            capabilitySids: List.unmodifiable([
              ?_bestieReadCapabilitySid,
              ?parentSid,
              for (final grant in plan.grants) grant.capabilitySid,
              if (spec.network == NetworkTier.all) capabilityInternetClientSid,
            ]),
            workingDirectory: spec.workspaceRoot,
            tempDir: tempDir,
            enforcement: enforcement,
          ),
          enforcement,
        );
      case ProvisionFailedResponse(:final operation, :final reason):
        return SandboxRefused('$operation: $reason');
      case SharedReadApplied() ||
          Reversed() ||
          AncestorsInspected() ||
          AncestorGrantApplied() ||
          AncestorGrantRefused():
        return const SandboxRefused('worker returned an unexpected response');
    }
  }

  /// Collects exact grants before the journal is committed.
  Future<List<SharedPermission>> inspectShared(
    String sid,
    List<String> roots,
    List<String> holes,
  ) async {
    final result = await _worker.send(
      GrantSharedRead(
        capabilitySid: sid,
        readRoots: roots,
        holes: holes,
        inspect: true,
      ),
    );
    return switch (result) {
      SharedReadApplied(:final entries) => entries,
      ProvisionFailedResponse(:final operation, :final reason) =>
        throw StateError('$operation: $reason'),
      _ => throw StateError('unexpected inspection response'),
    };
  }

  /// Mutates only verified entries belonging to this installation.
  Future<String?> changeShared(
    String sid,
    List<SharedPermission> entries, {
    required bool remove,
  }) async =>
      switch (await _worker.send(ChangeShared(sid, entries, remove: remove))) {
        SharedReadApplied() => null,
        ProvisionFailedResponse(:final operation, :final reason) =>
          '$operation: $reason',
        _ => 'unexpected permission response',
      };

  /// Grants the bestie-read capability [readRoots] RX with [holes] carved out,
  /// including absent secrets in the plan.
  /// Returns a failure reason, or null on success.
  Future<String?> grantSharedRead({
    required String capabilitySid,
    required List<String> readRoots,
    required List<String> holes,
  }) async {
    final response = await _worker.send(
      GrantSharedRead(
        capabilitySid: capabilitySid,
        readRoots: readRoots.where(_present).toList(),
        holes: holes,
      ),
    );
    return switch (response) {
      SharedReadApplied() => null,
      ProvisionFailedResponse(:final operation, :final reason) =>
        '$operation: $reason',
      _ => 'worker returned an unexpected response',
    };
  }

  /// Reverses a prior [grantSharedRead], over the same present paths.
  Future<Reversal> reverseSharedRead({
    required String capabilitySid,
    required List<String> readRoots,
    required List<String> holes,
  }) async {
    return _reverse(
      ReverseSharedRead(
        capabilitySid: capabilitySid,
        readRoots: readRoots.where(_present).toList(),
        holes: holes,
      ),
    );
  }

  /// Checks whether the capability can read the attributes of [ancestors].
  Future<AncestorInspection> inspectAncestorAttributes(
    List<String> ancestors,
  ) async {
    final capabilitySid = parentSid;
    if (capabilitySid == null || ancestors.isEmpty) {
      return const AncestorAttributesGranted();
    }
    final response = await _worker.send(
      InspectAncestors(capabilitySid: capabilitySid, paths: ancestors),
    );
    return switch (response) {
      AncestorsInspected(:final missing) =>
        missing.isEmpty
            ? const AncestorAttributesGranted()
            : AncestorAttributesMissing(missing),
      ProvisionFailedResponse(:final operation, :final reason) =>
        AncestorInspectionFailed('$operation: $reason'),
      _ => const AncestorInspectionFailed(
        'worker returned an unexpected response',
      ),
    };
  }

  /// Requests elevated attribute access on [ancestors] and checks the DACLs.
  Future<AncestorGrantOutcome> grantAncestorAttributes(
    List<String> ancestors, {
    Map<String, String> identities = const {},
    bool remove = false,
  }) async {
    final capabilitySid = parentSid;
    final executable = _helperExecutable;
    if (capabilitySid == null || executable == null) {
      return const AncestorGrantFailed('no elevated helper is configured');
    }
    final response = await _worker.send(
      GrantAncestors(
        capabilitySid: capabilitySid,
        paths: ancestors,
        identities: identities,
        remove: remove,
        executable: executable,
        leadingArguments: _helperArguments,
      ),
    );
    return switch (response) {
      AncestorGrantApplied() => const AncestorsGranted(),
      AncestorGrantRefused() => const AncestorGrantDeclined(),
      ProvisionFailedResponse(:final operation, :final reason) =>
        AncestorGrantFailed('$operation: $reason'),
      _ => const AncestorGrantFailed('worker returned an unexpected response'),
    };
  }

  /// Reclaims a stale workspace: revokes its write grants, on the workspace
  /// and on [widenedRoots] beyond it, and deletes its profile. Called by the
  /// repository's startup GC and reset.
  Future<Reversal> reverseWorkspace({
    required String profileName,
    required String workspaceRoot,
    required List<String> widenedRoots,
  }) async {
    return _reverse(
      ReverseWorkspace(
        profileName: profileName,
        workspaceRoot: workspaceRoot,
        widenedRoots: widenedRoots,
      ),
    );
  }

  /// Removes a session profile and its network exemption.
  Future<Reversal> releaseProfile(String name) =>
      _reverse(ReleaseProfile(name));

  /// Removes only this trustee from the approved target.
  Future<Reversal> releaseGrant(String sid, String path) =>
      _reverse(ReleaseGrant(sid, path));

  Future<Reversal> _reverse(ProvisionRequest request) async =>
      switch (await _worker.send(request)) {
        Reversed() => const ReversalSucceeded(),
        ProvisionFailedResponse(:final operation, :final reason) =>
          ReversalFailed('$operation: $reason'),
        _ => const ReversalFailed('unexpected reversal response'),
      };

  @override
  Future<void> release(Sandbox sandbox) async {}

  @override
  Future<void> dispose() {
    for (final job in _jobs.values) {
      job.close();
    }
    _jobs.clear();
    return _worker.close();
  }

  bool _isAlias(String path, Set<String> roots) {
    try {
      return roots.contains(_fs.directory(path).resolveSymbolicLinksSync());
    } on FileSystemException {
      return false;
    }
  }

  bool _present(String path) =>
      _fs.typeSync(path) != FileSystemEntityType.notFound;

  bool _coveredBySystem(String path) {
    return _systemRoots.any(
      (root) => _fs.path.equals(root, path) || _fs.path.isWithin(root, path),
    );
  }
}

/// Whether the bestie-read capability can read ancestor attributes.
sealed class AncestorInspection {
  /// Const base for the sealed hierarchy.
  const AncestorInspection();
}

/// The required attributes are readable.
final class AncestorAttributesGranted extends AncestorInspection {
  /// Const so it composes once.
  const AncestorAttributesGranted();
}

/// [missing] lack attribute access.
final class AncestorAttributesMissing extends AncestorInspection {
  /// Wraps the [missing] directories.
  const AncestorAttributesMissing(this.missing);

  /// The directories whose attributes the capability cannot read.
  final List<String> missing;
}

/// The DACLs could not be read, for [reason].
final class AncestorInspectionFailed extends AncestorInspection {
  /// Wraps the failure [reason].
  const AncestorInspectionFailed(this.reason);

  /// Why the DACLs could not be read.
  final String reason;
}

/// What came of the elevated ancestor grant.
sealed class AncestorGrantOutcome {
  /// Const base for the sealed hierarchy.
  const AncestorGrantOutcome();
}

/// Every ancestor now holds its attribute grant.
final class AncestorsGranted extends AncestorGrantOutcome {
  /// Const so it composes once.
  const AncestorsGranted();
}

/// The user declined the elevation prompt; nothing changed.
final class AncestorGrantDeclined extends AncestorGrantOutcome {
  /// Const so it composes once.
  const AncestorGrantDeclined();
}

/// The helper could not run or left missing attribute grants, for [reason].
final class AncestorGrantFailed extends AncestorGrantOutcome {
  /// Wraps the failure [reason].
  const AncestorGrantFailed(this.reason);

  /// Why the grant failed.
  final String reason;
}

/// A Windows [Sandbox] carrying the container SID and capabilities the host
/// rebuilds `SECURITY_CAPABILITIES` from, plus what it enforces.
class _ConfinedWindowsSandbox implements JobSandbox, SandboxRuntimeDiagnostics {
  const _ConfinedWindowsSandbox({
    required this.jobName,
    required this.containerSid,
    required this.capabilitySids,
    required this.workingDirectory,
    required this.tempDir,
    required this.enforcement,
  });

  @override
  final String jobName;

  @override
  final String containerSid;

  @override
  final List<String> capabilitySids;

  @override
  final String workingDirectory;

  @override
  final String tempDir;

  @override
  final SandboxEnforcement enforcement;

  @override
  String? runtimeHint(String output) {
    final text = output.toLowerCase();
    if (text.contains('getfinalpathnamebyhandle') &&
        (text.contains('access is denied') || text.contains('error 5'))) {
      return 'Windows blocked path resolution in the AppContainer. '
          'Granting write access may not help.';
    }
    return null;
  }
}

List<String> _defaultSystemRoots() => [
  for (final key in const [
    'SystemRoot',
    'ProgramFiles',
    'ProgramFiles(x86)',
    'ProgramW6432',
  ])
    ?Platform.environment[key],
];

/// Outcome of removing access from a Windows profile or capability.
sealed class Reversal {
  /// Base outcome.
  const Reversal();
}

/// All requested changes succeeded.
final class ReversalSucceeded extends Reversal {
  /// Successful removal.
  const ReversalSucceeded();
}

/// Removal failed. Retain recovery information for another attempt.
final class ReversalFailed extends Reversal {
  /// Describes the unsuccessful operation.
  const ReversalFailed(this.reason);

  /// The diagnostic returned by the host.
  final String reason;
}
