import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/src/readiness/sandbox_readiness_logic.dart';
import 'package:sandbox_repository/src/sandbox_repository_for_windows.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';
import 'package:sandbox_repository/src/windows_grant_journal.dart';
import 'package:sandbox_windows/sandbox_windows.dart';

/// Each launch policy owns a job. Removed capabilities survive only while
/// processes launched with that policy still need them.
@PartOf(SandboxRepositoryForWindows)
final class WindowsSession {
  WindowsSession(this.journal);

  final WindowsGrantJournal journal;
  SandboxWindows get backend => journal.backend;
  final _retired = <ProvisionPlan>[];
  ProvisionPlan? _active;
  Timer? _retry;
  Future<void>? _collecting;
  Object? _cleanupError;

  AccessTarget _target(String path) {
    final target = journal.targets.resolve(path);
    if (target is! AccessTarget || target.needsCreation) {
      throw StateError('Cannot verify $path');
    }
    return target;
  }

  StoredCapability _newGrant(
    AccessTarget target, [
    StoredAccess access = StoredAccess.modifyTree,
  ]) {
    final sid = backend.capabilitySid(journal.uniqueName('grant'));
    if (sid == null) throw StateError('Unable to derive Windows capability');
    return StoredCapability(
      path: target.path,
      identity: target.identity,
      sid: sid,
      access: access,
    );
  }

  Future<SandboxAcquisition> provision(SandboxSpec spec, DateTime now) async {
    journal.start();
    final root = _target(spec.workspaceRoot);
    final old = journal.own;
    final cache = journal.document.cache;
    final cached = cache
        .where(
          (g) =>
              p.windows.equals(g.path, root.path) &&
              g.identity == root.identity,
        )
        .firstOrNull;
    final workspace = (cached ?? _newGrant(root)).copyWith(lastSeen: now);
    if (old != null && old.workspaceSid != workspace.sid) {
      return const SandboxRefused('Workspace changed during this session');
    }
    final activeSids =
        _active?.grants.map((g) => g.capabilitySid).toSet() ?? <String>{};
    final grants = <StoredCapability>[...?old?.grants];
    final additions = <StoredCapability>[];
    final requested = <PlanGrant>[
      PlanGrant(root.path, workspace.sid, WindowsAccess.modifyTree),
    ];
    void include(String path, WindowsAccess access, [String? identity]) {
      final target = _target(path);
      if (identity != null &&
          (identity != target.identity ||
              path != target.path ||
              (access == WindowsAccess.readFile) !=
                  (target.kind == TargetKind.file))) {
        throw StateError('Read target changed: $path');
      }
      final stored = switch (access) {
        WindowsAccess.modifyTree => StoredAccess.modifyTree,
        WindowsAccess.readTree => StoredAccess.readTree,
        WindowsAccess.readFile => StoredAccess.readObject,
      };
      final held = grants
          .where(
            (g) =>
                activeSids.contains(g.sid) &&
                g.access == stored &&
                g.identity == target.identity &&
                p.windows.equals(g.path, target.path),
          )
          .firstOrNull;
      final grant = held ?? _newGrant(target, stored);
      if (held == null) additions.add(grant);
      requested.add(PlanGrant(target.path, grant.sid, access));
    }

    for (final path in spec.writableRoots) {
      if (!p.windows.equals(path, spec.workspaceRoot)) {
        include(path, WindowsAccess.modifyTree);
      }
    }
    for (final grant in spec.directoryGrants.entries) {
      include(grant.key, WindowsAccess.readTree, grant.value);
    }
    for (final grant in spec.fileGrants.entries) {
      include(grant.key, WindowsAccess.readFile, grant.value);
    }
    final profiles = <String>[...?old?.profiles];
    final kind = spec.network == NetworkTier.none ? 'offline' : 'online';
    final existing = profiles
        .where((p) => p.startsWith('bestie.$kind.'))
        .firstOrNull;
    final profile = existing ?? journal.uniqueName(kind);
    final plan = ProvisionPlan(
      profileName: profile,
      jobName: journal.uniqueName('job'),
      grants: requested,
      network: spec.network,
    );
    final entry = WindowsSessionEntry(
      id: journal.id,
      workspaceSid: workspace.sid,
      profiles: [...profiles, if (existing == null) profile],
      grants: [...grants, ...additions],
    );
    journal.record(
      entry,
      cache: [
        for (final c in cache)
          if (c != cached) c,
        workspace,
      ],
    );
    var applied = false;
    try {
      if (!backend.openJob(plan.jobName)) {
        return const SandboxRefused('Cannot create process job');
      }
      final result = await backend.acquire(spec, plan: plan);
      if (result is! SandboxAcquired) {
        return SandboxRefused('Windows provisioning failed: ${result.failure}');
      }
      for (final grant in [workspace, ...grants, ...additions]) {
        if (requested.any((g) => g.capabilitySid == grant.sid) &&
            _target(grant.path).identity != grant.identity) {
          return SandboxRefused(
            'Target changed during provisioning: ${grant.path}',
          );
        }
      }
      if (_active case final previous?) _retired.add(previous);
      _active = plan;
      applied = true;
      await _prune();
      return result;
    } finally {
      if (!applied) {
        backend.retireJob(plan.jobName, force: true);
        for (final grant in additions) {
          await journal.release(grant);
        }
        if (existing == null) {
          WindowsGrantJournal.check(await backend.releaseProfile(profile));
        }
        if (cached == null) await journal.release(workspace);
        journal.record(old, cache: cache);
      }
    }
  }

  Future<void> _prune() async {
    _retired.removeWhere(
      (plan) => backend.retireJob(plan.jobName, force: false),
    );
    final live = [
      ?_active,
      ..._retired,
    ].expand((p) => p.grants).map((g) => g.capabilitySid).toSet();
    final entry = journal.own;
    if (entry == null) return;
    for (final grant in entry.grants.where((g) => !live.contains(g.sid))) {
      await journal.release(grant);
    }
    journal.record(
      entry.copyWith(
        grants: entry.grants.where((g) => live.contains(g.sid)).toList(),
      ),
    );
    _cleanupError = null;
    if (_retired.isNotEmpty) {
      _retry ??= Timer(const Duration(seconds: 2), () {
        _retry = null;
        _collecting = journal.locked(_prune).catchError((Object error) {
          _cleanupError = error;
        });
      });
    }
  }

  Object? get cleanupError => _cleanupError;

  Future<void> stop() async {
    await _collecting;
    stopLocked();
  }

  void stopLocked() {
    _retry?.cancel();
    _retry = null;
    for (final plan in [?_active, ..._retired]) {
      backend.retireJob(plan.jobName, force: true);
    }
    _active = null;
    _retired.clear();
  }
}
