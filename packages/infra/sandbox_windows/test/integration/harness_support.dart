// Shared plumbing for the standalone integration harnesses.
import 'dart:io';

import 'package:sandbox/sandbox.dart';
import 'package:sandbox_windows/sandbox_windows.dart';

/// The real provisioning worker isolate; a probe is pointless without it.
Future<SandboxWorker> spawnWorker() async =>
    switch (await Win32SandboxWorker.spawn()) {
      SandboxWorkerCreateSucceeded(:final worker) => worker,
      SandboxWorkerCreateFailed(:final message) => throw StateError(
        'sandbox worker isolate failed to spawn: $message',
      ),
    };

/// Owns the disposable profile and capabilities for a standalone probe.
final class HarnessWindows extends SandboxWindows {
  HarnessWindows(super.worker, {super.bestieReadCapabilitySid});
  final _profile = 'bestie.harness.${DateTime.now().microsecondsSinceEpoch}';
  final _grants = <String, String>{};
  int _generation = 0;

  @override
  Future<SandboxAcquisition> acquire(
    SandboxSpec spec, {
    ProvisionPlan? plan,
  }) async {
    // Grant the canonical directory even when TEMP uses an 8.3 alias.
    final roots = {
      for (final path in spec.writableRoots)
        Directory(path).resolveSymbolicLinksSync(),
    };
    for (final path in _grants.keys.toList()) {
      if (!roots.contains(path)) {
        if (await releaseGrant(_grants[path]!, path) is ReversalFailed) {
          throw StateError('cannot release $path');
        }
        _grants.remove(path);
      }
    }
    final job = '$_profile.${++_generation}';
    if (!openJob(job)) throw StateError('job creation failed');
    final grants = <PlanGrant>[];
    for (final root in roots) {
      final sid = _grants.putIfAbsent(
        root,
        () => capabilitySid('$job.${grants.length}')!,
      );
      grants.add(PlanGrant(root, sid, WindowsAccess.modifyTree));
    }
    final result = await super.acquire(
      spec,
      plan: ProvisionPlan(
        profileName: _profile,
        jobName: job,
        network: spec.network,
        grants: grants,
      ),
    );
    if (result is SandboxRefused) throw StateError(result.reason);
    return result;
  }

  Future<void> cleanup() async {
    for (final grant in _grants.entries) {
      if (await releaseGrant(grant.value, grant.key) is ReversalFailed) {
        throw StateError('cannot release ${grant.key}');
      }
    }
    if (await releaseProfile(_profile) is ReversalFailed) {
      throw StateError('cannot release $_profile');
    }
  }
}
