import 'package:clock/clock.dart';
import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/src/host_preparation.dart';
import 'package:sandbox_repository/src/sandbox_plan.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_read_policy.dart';
import 'package:sandbox_repository/src/sandbox_readiness.dart';
import 'package:sandbox_repository/src/sandbox_repository.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';
import 'package:sandbox_repository/src/windows_grant_journal.dart';
import 'package:sandbox_repository/src/windows_session.dart';
import 'package:sandbox_windows/sandbox_windows.dart';

/// The Windows sandbox lifecycle: read the world, write the jail. The DACLs,
/// not the store, say what is granted; the store only says what to take back,
/// at the startup GC, on reset, and when a spec narrows.
@repository
class SandboxRepositoryForWindows extends SandboxRepository {
  SandboxRepositoryForWindows({
    required SandboxWindows sandboxBackend,
    required SandboxGrantStore store,
    required String bestieReadCapabilitySid,
    required SandboxReadPolicy readPolicy,
    required SandboxTargets targets,
    required SandboxLocks locks,
    Clock clock = const Clock(),
    Duration staleAfter = const Duration(days: 30),
  }) : _sandboxBackend = sandboxBackend,
       _journal = WindowsGrantJournal(store, locks, sandboxBackend, targets),
       _bestieReadCapabilitySid = bestieReadCapabilitySid,
       _readPolicy = readPolicy,
       _clock = clock,
       _staleAfter = staleAfter,
       super(sandboxBackend, targets: targets, preparesHost: true);

  final SandboxWindows _sandboxBackend;
  final WindowsGrantJournal _journal;
  late final _session = WindowsSession(_journal);
  final String _bestieReadCapabilitySid;
  final SandboxReadPolicy _readPolicy;
  final Clock _clock;
  final Duration _staleAfter;

  @override
  Future<bool> hostPrepared() => _journal.locked(() async {
    if (_journal.document.resetting) {
      throw StateError('Windows cleanup is incomplete. Retry Reset sandbox.');
    }
    return _journal.document.read == _desiredRead &&
        _journal.document.pendingRead == null;
  });

  @override
  Future<HostPreparation> prepareHost(SandboxSpec spec, SandboxSetup setup) =>
      _journal.locked(() async {
        await _journal.recover();
        if (_journal.document.resetting) {
          return const HostPreparationFailed('Retry Reset sandbox first.');
        }
        if (_journal.hasPeers && _journal.document.read != _desiredRead) {
          return const HostPreparationFailed(
            'Close other Bestie sandbox sessions before changing '
            'shared permissions.',
          );
        }
        if (setup == SandboxSetup.withParentAccess) {
          final failure = await _prepareParents(spec);
          if (failure != null) return failure;
        }
        final current = _journal.document;
        if (current.pendingRead case final pending?) {
          await _reverseRead(pending);
          _journal.save(current.copyWith(pendingRead: null));
        }
        if (current.read == _desiredRead) return const HostPrepared();
        if (current.read case final previous?) {
          await _reverseRead(previous);
        }
        final inspected = _desiredRead.policyVersion >= 2
            ? await _sandboxBackend.inspectShared(
                _desiredRead.capabilitySid,
                _desiredRead.readRoots,
                _desiredRead.holes,
              )
            : const <SharedPermission>[];
        _journal.save(
          _journal.document.copyWith(
            read: null,
            pendingRead: _desiredRead,
            shared: [
              for (final entry in inspected)
                StoredCapability(
                  path: entry.path,
                  identity: entry.identity,
                  sid: _desiredRead.capabilitySid,
                  owned: entry.owned,
                  access: entry.recursive
                      ? StoredAccess.readTree
                      : StoredAccess.readObject,
                ),
            ],
          ),
        );
        final reason = _desiredRead.policyVersion >= 2
            ? await _sandboxBackend.changeShared(
                _desiredRead.capabilitySid,
                inspected,
                remove: false,
              )
            : await _sandboxBackend.grantSharedRead(
                capabilitySid: _desiredRead.capabilitySid,
                readRoots: _desiredRead.readRoots,
                holes: _desiredRead.holes,
              );
        if (reason != null) return HostPreparationFailed(reason);
        _journal.save(
          _journal.document.copyWith(read: _desiredRead, pendingRead: null),
        );
        return const HostPrepared();
      });

  @override
  Future<bool> canAddParentAccess() async {
    final current = plan;
    if (current is! SandboxPlanned || readiness.value is! SandboxReady) {
      return false;
    }
    return await _sandboxBackend.inspectAncestorAttributes(
          _parents(current.spec),
        )
        is AncestorAttributesMissing;
  }

  List<String> _parents(SandboxSpec spec) => uncoveredAncestorsOf(
    roots: [..._readPolicy.readRoots, spec.workspaceRoot],
    systemRoots: _sandboxBackend.systemRoots,
    context: p.windows,
  );
  Future<HostPreparationFailed?> _prepareParents(SandboxSpec spec) async {
    switch (await _sandboxBackend.inspectAncestorAttributes(_parents(spec))) {
      case AncestorAttributesGranted():
        return null;
      case AncestorInspectionFailed(:final reason):
        return HostPreparationFailed(reason);
      case AncestorAttributesMissing(:final missing):
        final sid = _sandboxBackend.parentSid;
        if (sid == null) {
          return const HostPreparationFailed('Missing parent capability');
        }
        final before = _journal.document;
        final entries = <StoredCapability>[];
        for (final path in missing) {
          final target = _journal.targets.resolve(path);
          if (target is! AccessTarget ||
              target.needsCreation ||
              !p.windows.equals(target.path, path)) {
            return HostPreparationFailed('Cannot verify $path');
          }
          entries.add(
            StoredCapability(
              path: path,
              identity: target.identity,
              sid: sid,
              access: StoredAccess.attributes,
            ),
          );
        }
        _journal.save(
          before.copyWith(
            pendingParents: [...before.pendingParents, ...entries],
          ),
        );
        switch (await _sandboxBackend.grantAncestorAttributes(
          missing,
          identities: {for (final entry in entries) entry.path: entry.identity},
        )) {
          case AncestorsGranted():
            _journal.save(
              before.copyWith(parents: [...before.parents, ...entries]),
            );
            return null;
          case AncestorGrantDeclined():
            _journal.save(before);
            return const HostPreparationFailed(
              'Administrator approval was declined. '
              'Try standard setup instead.',
            );
          case AncestorGrantFailed(:final reason):
            return HostPreparationFailed(reason);
        }
    }
  }

  Future<void> _reverseRead(SandboxReadGrant read) async {
    if (read.policyVersion >= 2) {
      final reason = await _sandboxBackend.changeShared(read.capabilitySid, [
        for (final entry in _journal.document.shared.reversed)
          SharedPermission(
            entry.path,
            entry.identity,
            recursive: entry.access == StoredAccess.readTree,
            owned: entry.owned,
          ),
      ], remove: true);
      if (reason != null) throw StateError(reason);
      return;
    }
    WindowsGrantJournal.check(
      await _sandboxBackend.reverseSharedRead(
        capabilitySid: read.capabilitySid,
        readRoots: read.readRoots,
        holes: read.holes,
      ),
    );
  }

  @override
  String? get hostFailure => _session.cleanupError?.toString();

  @override
  Future<SandboxAcquisition> provision(SandboxSpec spec) => _journal.locked(
    () async {
      await _journal.recover();
      if (_journal.document.resetting ||
          _journal.document.read != _desiredRead ||
          _journal.document.pendingRead != null) {
        return const SandboxRefused('Shared sandbox permissions changed');
      }
      final cutoff = _clock.now().subtract(_staleAfter);
      for (final cached in _journal.document.cache) {
        if (cached.lastSeen!.isBefore(cutoff) &&
            !_journal.document.sessions.any(
              (e) => e.workspaceSid == cached.sid,
            ) &&
            !p.windows.equals(cached.path, spec.workspaceRoot)) {
          await _journal.release(cached);
          _journal.save(
            _journal.document.copyWith(
              cache: _journal.document.cache.where((c) => c != cached).toList(),
            ),
          );
        }
      }
      if (verifyProvision(spec) case final reason?) {
        return SandboxRefused(reason);
      }
      return _session.provision(spec, _clock.now());
    },
  );

  @override
  Future<PolicyChange> resetHost() => _clean(reset: true);

  @override
  Future<PolicyChange> closeHost() => _clean(reset: false);

  Future<PolicyChange> _beginReset() async {
    final before = _journal.document;
    final identities = <String, String>{};
    for (final entry in [...before.parents, ...before.pendingParents]) {
      final current = _journal.targets.resolve(entry.path);
      if (entry.sid != _sandboxBackend.parentSid ||
          entry.access != StoredAccess.attributes ||
          current is! AccessTarget ||
          current.needsCreation ||
          current.identity != entry.identity ||
          !p.windows.equals(current.path, entry.path)) {
        return PolicyRejected(
          'Cannot verify parent permission on ${entry.path}',
        );
      }
      identities[entry.path] = entry.identity;
    }
    _journal.save(before.copyWith(resetting: true));
    if (identities.isEmpty) return const PolicyApplied();
    final outcome = await _sandboxBackend.grantAncestorAttributes(
      identities.keys.toList(),
      identities: identities,
      remove: true,
    );
    switch (outcome) {
      case AncestorGrantDeclined():
        _journal.save(before);
        return before.resetting
            ? const PolicyRejected('Cleanup incomplete. Retry reset.')
            : const ResetBlocked(
                'Administrator cleanup declined. Retry reset.',
              );
      case AncestorGrantFailed(:final reason):
        return PolicyRejected(
          'Parent cleanup incomplete. Retry reset. $reason',
        );
      case AncestorsGranted():
        _journal.save(
          _journal.document.copyWith(
            parents: const [],
            pendingParents: const [],
          ),
        );
        return const PolicyApplied();
    }
  }

  Future<PolicyChange> _clean({required bool reset}) async {
    try {
      if (!reset && !_journal.started) return const PolicyApplied();
      if (!reset) await _session.stop();
      return await _journal.locked(() async {
        if (reset) {
          await _journal.recover();
          if (_journal.hasPeers) {
            return const ResetBlocked(
              'Close other Bestie sandbox sessions before resetting.',
            );
          }
          final result = await _beginReset();
          if (result is PolicyRejected) return result;
          _session.stopLocked();
        }
        if (_journal.own case final session?) {
          await _journal.reverse(session);
          _journal.record(null);
        }
        if (reset) {
          for (final grant in _journal.document.cache) {
            await _journal.release(grant);
          }
          for (final read in [
            ?_journal.document.read,
            ?_journal.document.pendingRead,
          ]) {
            await _reverseRead(read);
          }
          _journal.save(const SandboxGrants());
        }
        return const PolicyApplied();
      });
    } on Object catch (error) {
      return PolicyRejected('Windows sandbox cleanup failed: $error');
    } finally {
      if (!reset) _journal.close();
    }
  }

  SandboxReadGrant get _desiredRead => SandboxReadGrant(
    capabilitySid: _bestieReadCapabilitySid,
    readRoots: _readPolicy.readRoots,
    holes: _readPolicy.holes,
    policyVersion: _readPolicy.policyVersion,
  );
}
