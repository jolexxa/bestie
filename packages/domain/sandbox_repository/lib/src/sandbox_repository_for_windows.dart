import 'package:clock/clock.dart';
import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/src/host_preparation.dart';
import 'package:sandbox_repository/src/sandbox_policy.dart';
import 'package:sandbox_repository/src/sandbox_read_policy.dart';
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

  /// Prepared once the shared read grant matches the policy and every
  /// ancestor is listable.
  @override
  Future<bool> hostPrepared(SandboxSpec spec) async {
    if (!await _journal.locked(
      () async =>
          _journal.document.read == _desiredRead &&
          _journal.document.pendingRead == null,
    )) {
      return false;
    }
    return await _sandboxBackend.unlistedAncestors(_ancestorsOf(spec))
        is AncestorsListable;
  }

  /// The elevated ancestor grant for whatever is missing, then the shared
  /// read reconcile. A declined prompt stops before the walk over home.
  @override
  Future<HostPreparation> prepareHost(
    SandboxSpec spec,
  ) => _journal.locked(() async {
    await _journal.recover();
    if (_journal.hasPeers && _journal.document.read != _desiredRead) {
      return const HostPreparationFailed(
        'Close other Bestie sandbox sessions before changing '
        'shared permissions.',
      );
    }
    switch (await _sandboxBackend.unlistedAncestors(_ancestorsOf(spec))) {
      case AncestorsListable():
        break;
      case AncestorInspectionFailed(:final reason):
        return HostPreparationFailed(reason);
      case AncestorsUnlisted(:final missing):
        switch (await _sandboxBackend.grantAncestorListing(missing)) {
          case AncestorsGranted():
            break;
          case AncestorGrantDeclined():
            return const HostPreparationDeclined();
          case AncestorGrantFailed(:final reason):
            return HostPreparationFailed(reason);
        }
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
    _journal.save(
      _journal.document.copyWith(read: null, pendingRead: _desiredRead),
    );
    final reason = await _sandboxBackend.grantSharedRead(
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

  Future<void> _reverseRead(SandboxReadGrant read) async {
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
      if (_journal.document.read != _desiredRead ||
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

  List<String> _ancestorsOf(SandboxSpec spec) => unlistedAncestorsOf(
    roots: [
      ..._readPolicy.readRoots,
      spec.workspaceRoot,
    ],
    systemRoots: _sandboxBackend.systemRoots,
    context: p.windows,
  );
}
