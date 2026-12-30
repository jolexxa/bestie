import 'dart:math';

import 'package:intentions/intentions.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/src/sandbox_repository_for_windows.dart';
import 'package:sandbox_repository/src/sandbox_targets.dart';
import 'package:sandbox_windows/sandbox_windows.dart';

/// Every operation reads a fresh document under the same cross-process lock
/// as the corresponding native mutations.
@PartOf(SandboxRepositoryForWindows)
final class WindowsGrantJournal {
  WindowsGrantJournal(this.store, this.locks, this.backend, this.targets);

  final SandboxGrantStore store;
  final SandboxLocks locks;
  final SandboxWindows backend;
  final SandboxTargets targets;
  final _random = Random.secure();
  late final int id =
      1 + _random.nextInt(1 << 24) * (1 << 23) + _random.nextInt(1 << 23);
  SandboxLease? _lease;
  late SandboxGrants _document;

  SandboxGrants get document => _document;

  String uniqueName(String prefix) {
    final suffix = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'bestie.$prefix.$suffix';
  }

  Future<T> locked<T>(Future<T> Function() action) async {
    final lock = await locks.transaction();
    try {
      _document = switch (store.read()) {
        StoreLoaded(:final value) => value,
        StoreAbsent() => const SandboxGrants(),
        StoreCorrupt(:final reason) ||
        StoreUnreadable(:final reason) => throw StateError(reason),
      };
      return await action();
    } finally {
      lock.release();
    }
  }

  void save(SandboxGrants next) {
    if (next == _document) return;
    if (store.save(next) case StoreWriteFailed(:final reason)) {
      throw StateError(reason);
    }
    _document = next;
  }

  void start() {
    _lease ??=
        locks.trySession(id) ??
        (throw StateError('session identity collision'));
  }

  bool get started => _lease != null;

  void close() {
    _lease?.release();
    _lease = null;
  }

  WindowsSessionEntry? get own =>
      document.sessions.where((s) => s.id == id).firstOrNull;
  bool get hasPeers => document.sessions.any((s) => s.id != id);

  void record(WindowsSessionEntry? session, {List<StoredCapability>? cache}) {
    save(
      document.copyWith(
        cache: cache ?? document.cache,
        sessions: [
          for (final entry in document.sessions)
            if (entry.id != id) entry,
          ?session,
        ],
      ),
    );
  }

  Future<void> release(StoredCapability grant) async {
    final target = targets.resolve(grant.path);
    if (target is AccessTarget && target.needsCreation) return;
    if (grant.access == StoredAccess.readObject &&
        target is AccessTarget &&
        target.identity != grant.identity) {
      return;
    }
    if (target is! AccessTarget ||
        target.identity != grant.identity ||
        target.path != grant.path) {
      throw StateError('Cannot verify cleanup target ${grant.path}');
    }
    check(await backend.releaseGrant(grant.sid, grant.path));
  }

  Future<void> reverse(WindowsSessionEntry entry) async {
    for (final grant in entry.grants) {
      await release(grant);
    }
    for (final profile in entry.profiles) {
      check(await backend.releaseProfile(profile));
    }
  }

  /// Reclaim abandoned sessions only while holding their lifetime locks.
  Future<void> recover() async {
    for (final session in document.sessions) {
      if (session.id == id && started) continue;
      final lease = locks.trySession(session.id);
      if (lease == null) continue;
      try {
        await reverse(session);
        save(
          document.copyWith(
            sessions: document.sessions
                .where((s) => s.id != session.id)
                .toList(),
          ),
        );
      } finally {
        lease.release();
      }
    }
    for (final legacy in document.workspaces) {
      check(
        await backend.reverseWorkspace(
          profileName: legacy.profileName,
          workspaceRoot: legacy.workspaceRoot,
          widenedRoots: legacy.widenedRoots,
        ),
      );
      save(
        document.copyWith(
          workspaces: document.workspaces.where((w) => w != legacy).toList(),
        ),
      );
    }
  }

  static void check(Reversal result) {
    if (result case ReversalFailed(:final reason)) throw StateError(reason);
  }
}
