import 'dart:async';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_grant_store/sandbox_grant_store.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:test/test.dart';

class _Locks extends Mock implements SandboxLocks {}

class _Lease extends Mock implements SandboxLease {}

class _Targets extends Mock implements SandboxTargets {}

class _MockSandboxBackend extends Mock implements SandboxWindows {}

class _FakeWindowsSandbox implements WindowsSandbox {
  @override
  String get containerSid => 'S-container';

  @override
  List<String> get capabilitySids => const [];

  @override
  String get workingDirectory => r'C:\Users\cow\ws';

  @override
  String get tempDir => r'C:\pkg\AC\Temp';
}

const _enforcement = SandboxEnforcement(
  enforced: {
    SandboxCapability.filesystemRead,
    SandboxCapability.filesystemWrite,
  },
  network: NetworkConfined(NetworkTier.none),
  backend: 'AppContainer',
);

final _now = DateTime.utc(2026, 8, 15);

const _home = r'C:\Users\cow';
const _ws = r'C:\Users\cow\ws';
const _ancestors = [r'C:\', r'C:\Users'];
const _pubCache = r'C:\Users\cow\.pub-cache';
const _cargo = r'C:\Users\cow\.cargo';

SandboxPlanned _planned(String workspace) =>
    SandboxPlanned(spec: _spec(workspace), failClosed: true);

SandboxSpec _spec(String workspace) => SandboxSpec(workspaceRoot: workspace);

void main() {
  setUpAll(() {
    registerFallbackValue(_spec(r'C:\'));
    registerFallbackValue(_FakeWindowsSandbox());
    registerFallbackValue(<String>[]);
  });

  late _MockSandboxBackend guard;
  late _Targets targets;
  late FileSystem fs;
  late SandboxGrantStore store;
  late _Locks locks;
  SandboxGrants load() => switch (store.read()) {
    StoreLoaded(:final value) => value,
    StoreAbsent() => const SandboxGrants(),
    _ => throw StateError('bad store'),
  };

  const policy = SandboxReadPolicy(
    readRoots: [_home],
    holes: [r'C:\Users\cow\.ssh'],
    policyVersion: 1,
  );
  const desiredRead = SandboxReadGrant(
    capabilitySid: 'S-cap',
    readRoots: [_home],
    holes: [r'C:\Users\cow\.ssh'],
    policyVersion: 1,
  );

  setUp(() {
    guard = _MockSandboxBackend();
    locks = _Locks();
    when(locks.transaction).thenAnswer((_) async => _Lease());
    when(() => locks.trySession(any())).thenAnswer((_) => _Lease());
    when(
      () => guard.capabilitySid(any()),
    ).thenAnswer((c) => c.positionalArguments.first as String);
    when(() => guard.openJob(any())).thenReturn(true);
    when(
      () => guard.retireJob(any(), force: any(named: 'force')),
    ).thenReturn(true);
    when(
      () => guard.releaseGrant(any(), any()),
    ).thenAnswer((_) async => const ReversalSucceeded());
    when(
      () => guard.releaseProfile(any()),
    ).thenAnswer((_) async => const ReversalSucceeded());
    targets = _Targets();
    when(() => targets.directory(any())).thenReturn(true);
    when(() => targets.resolve(any())).thenAnswer((call) {
      final path = call.positionalArguments.single as String;
      return AccessTarget(path, path, path, 'id');
    });
    fs = MemoryFileSystem.test();
    store = SandboxGrantStore(
      file: '/home/.bestie/sandboxes.json',
      fileSystem: fs,
    );

    when(() => guard.acquire(any(), plan: any(named: 'plan'))).thenAnswer(
      (_) async => SandboxAcquired(_FakeWindowsSandbox(), _enforcement),
    );
    when(() => guard.systemRoots).thenReturn(const []);
    when(
      () => guard.unlistedAncestors(any()),
    ).thenAnswer((_) async => const AncestorsListable());
    when(
      () => guard.grantAncestorListing(any()),
    ).thenAnswer((_) async => const AncestorsGranted());
    when(
      () => guard.grantSharedRead(
        capabilitySid: any(named: 'capabilitySid'),
        readRoots: any(named: 'readRoots'),
        holes: any(named: 'holes'),
      ),
    ).thenAnswer((_) async => null);
    when(
      () => guard.reverseSharedRead(
        capabilitySid: any(named: 'capabilitySid'),
        readRoots: any(named: 'readRoots'),
        holes: any(named: 'holes'),
      ),
    ).thenAnswer((_) async => const ReversalSucceeded());
    when(
      () => guard.reverseWorkspace(
        profileName: any(named: 'profileName'),
        workspaceRoot: any(named: 'workspaceRoot'),
        widenedRoots: any(named: 'widenedRoots'),
      ),
    ).thenAnswer((_) async => const ReversalSucceeded());
    when(() => guard.release(any())).thenAnswer((_) async {});
    when(() => guard.dispose()).thenAnswer((_) async {});
  });

  SandboxRepositoryForWindows repository({
    Duration staleAfter = const Duration(days: 30),
  }) => SandboxRepositoryForWindows(
    sandboxBackend: guard,
    locks: locks,
    targets: targets,
    store: store,
    bestieReadCapabilitySid: 'S-cap',
    readPolicy: policy,
    clock: Clock.fixed(_now),
    staleAfter: staleAfter,
  );

  /// A repository warmed for [workspace] and initialized through the gate.
  Future<SandboxRepositoryForWindows> readied([
    String workspace = _ws,
  ]) async {
    final repo = repository()..adopt(_planned(workspace));
    await pumpEventQueue();
    await repo.initialize();
    return repo;
  }

  SandboxPolicy settings(
    List<String> saved,
    WriteGrantScope scope, {
    bool failClosed = true,
  }) => SandboxPolicy(
    platform: WindowsPlatform(
      architecture: OSArchitecture.windowsX64,
      homeDir: _home,
      workingDirectory: _ws,
      tempDir: '',
      bestieDir: '',
      configFile: '',
      conversationsDir: '',
      curlLibraryPath: '',
      caCertPath: '',
      creditsPath: '',
      serverExecutable: const ProgramCommand(executable: ''),
    ),
    model: SandboxPlatformModel.windows,
    workspace: _ws,
    programRoots: const [],
    saved: saved,
    scope: scope,
    network: NetworkTier.none,
    failClosed: failClosed,
  );

  test(
    'refuses a saved directory replaced while waiting for the Windows lock',
    () async {
      store.save(const SandboxGrants(read: desiredRead));
      final repo = repository();
      when(() => guard.unlistedAncestors(any())).thenAnswer((_) async {
        when(locks.transaction).thenAnswer((_) async {
          when(() => targets.resolve(_pubCache)).thenReturn(
            const AccessTarget(_pubCache, _pubCache, _pubCache, 'changed'),
          );
          return _Lease();
        });
        return const AncestorsListable();
      });
      repo.configure(settings([_pubCache], WriteGrantScope.persistent));
      await pumpEventQueue();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verifyNever(() => guard.openJob(any()));
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
      expect(load().sessions, isEmpty);
      await repo.dispose();
    },
  );

  for (final scope in WriteGrantScope.values) {
    test('reclaims native capabilities on disposal ($scope)', () async {
      store.save(const SandboxGrants(read: desiredRead));
      final repo = repository()..configure(settings([_pubCache], scope));
      await repo.readiness.firstWhere((state) => state is SandboxReady);
      final ask = repo.evaluate(_cargo) as NeedsConsent;
      when(() => targets.approve(ask.target)).thenReturn(ask.target);
      when(() => guard.acquire(any(), plan: any(named: 'plan'))).thenAnswer(
        (_) async => SandboxAcquired(
          _FakeWindowsSandbox(),
          _enforcement.copyWith(writableRoots: [_ws, _pubCache, _cargo]),
        ),
      );
      final change = await repo.grant(
        ask,
        cancelled: () => false,
        persist: (path) {
          repo.configure(settings([_pubCache, path], scope));
          return const PolicyApplied();
        },
      );
      expect(change, isA<PolicyApplied>());
      final entry = load().sessions.single;
      expect(entry.grants.map((g) => g.path), [_pubCache, _cargo]);
      await repo.dispose();
      await repo.dispose();
      for (final grant in entry.grants) {
        verify(() => guard.releaseGrant(grant.sid, grant.path)).called(1);
      }
      expect(load().sessions, isEmpty);
      expect(load().cache.single.path, _ws);
    });
  }

  group('readiness gate', () {
    test('starts disabled and cannot acquire before setup', () async {
      final repo = repository();
      expect(repo.readiness.value, isA<SandboxDisabled>());
      expect(await repo.acquire(_spec(_ws)), isA<SandboxInitializing>());
    });

    test(
      'skipping blocks tools and grants even with fallback enabled',
      () async {
        final repo = repository()
          ..configure(settings([], WriteGrantScope.session));
        await repo.readiness.firstWhere(
          (s) => s is SandboxAwaitingInitialization,
        );
        expect(repo.evaluate(_cargo), isA<AccessDenied>());
        repo
          ..skipInitialization()
          ..configure(settings([], WriteGrantScope.session, failClosed: false));
        expect(repo.readiness.value, isA<SandboxInitializationSkipped>());
        expect(repo.evaluate(_cargo), isA<AccessDenied>());
        expect(await repo.confine(), isA<ConfinementRefused>());
        expect(
          await repo.confine(requirePlannedSandbox: true),
          isA<ConfinementRefused>(),
        );
        verifyNever(() => guard.openJob(any()));
        await repo.initialize();
        expect(repo.readiness.value, isA<SandboxReady>());
        expect(await repo.confine(), isA<Confined>());
        await repo.dispose();
      },
    );

    test('tools refuse promptly and late provisioning cannot undo disable', () {
      fakeAsync((time) {
        store.save(const SandboxGrants(read: desiredRead));
        final pending = Completer<SandboxAcquisition>();
        when(
          () => guard.acquire(any(), plan: any(named: 'plan')),
        ).thenAnswer((_) => pending.future);
        final repo = repository()
          ..configure(settings([], WriteGrantScope.session, failClosed: false));
        final seen = <SandboxReadiness>[];
        final subscription = repo.readiness.listen(seen.add);
        time.flushMicrotasks();
        expect(repo.readiness.value, isA<SandboxProvisioning>());
        expect(repo.evaluate(_cargo), isA<AccessDenied>());
        final decisions = <ConfinementDecision>[];
        unawaited(repo.confine().then(decisions.add));
        unawaited(
          repo.confine(requirePlannedSandbox: true).then(decisions.add),
        );
        time.flushMicrotasks();
        expect(decisions, [
          isA<ConfinementRefused>(),
          isA<ConfinementRefused>(),
        ]);
        repo.configure(null);
        expect(repo.readiness.value, isA<SandboxDisabled>());
        unawaited(repo.confine().then(decisions.add));
        time.flushMicrotasks();
        expect(decisions.last, isA<Unconfined>());
        pending.complete(SandboxAcquired(_FakeWindowsSandbox(), _enforcement));
        time.flushMicrotasks();
        expect(seen.last, isA<SandboxDisabled>());
        expect(seen.whereType<SandboxReady>(), isEmpty);
        unawaited(subscription.cancel());
        unawaited(repo.dispose());
        time.flushMicrotasks();
        verify(() => guard.release(any())).called(1);
      });
    });

    test(
      'a fresh store awaits initialization rather than walking home',
      () async {
        final repo = repository()..adopt(_planned(_ws));
        await pumpEventQueue();

        expect(repo.readiness.value, isA<SandboxAwaitingInitialization>());
        verifyNever(
          () => guard.grantSharedRead(
            capabilitySid: any(named: 'capabilitySid'),
            readRoots: any(named: 'readRoots'),
            holes: any(named: 'holes'),
          ),
        );
        verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
      },
    );

    test('a recorded read grant with listable ancestors is prepared', () async {
      store.save(const SandboxGrants(read: desiredRead));

      final repo = repository()..adopt(_planned(_ws));
      await pumpEventQueue();

      expect(repo.readiness.value, isA<SandboxReady>());
      verify(() => guard.acquire(any(), plan: any(named: 'plan'))).called(1);
    });

    test(
      'a recorded read grant with unlisted ancestors still awaits',
      () async {
        store.save(const SandboxGrants(read: desiredRead));
        when(
          () => guard.unlistedAncestors(any()),
        ).thenAnswer((_) async => const AncestorsUnlisted([r'C:\']));

        final repo = repository()..adopt(_planned(_ws));
        await pumpEventQueue();

        expect(repo.readiness.value, isA<SandboxAwaitingInitialization>());
      },
    );

    test('refuses while the shared read walk is in flight', () async {
      final walked = Completer<String?>();
      when(
        () => guard.grantSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      ).thenAnswer((_) => walked.future);
      final repo = repository()..adopt(_planned(_ws));
      await pumpEventQueue();
      final initialized = repo.initialize();
      await pumpEventQueue();

      expect(repo.readiness.value, isA<SandboxPreparingHost>());
      expect(await repo.acquire(_spec(_ws)), isA<SandboxInitializing>());
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));

      walked.complete(null);
      await initialized;
      expect(repo.readiness.value, isA<SandboxReady>());
    });

    test('provisions the workspace on initialize, ahead of the first '
        'command', () async {
      final repo = await readied();

      expect(repo.readiness.value, isA<SandboxReady>());
      verify(() => guard.acquire(any(), plan: any(named: 'plan'))).called(1);
      expect(await repo.acquire(_spec(_ws)), isA<SandboxAcquired>());
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
    });

    test('fails initialization when the shared read grant fails', () async {
      when(
        () => guard.grantSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      ).thenAnswer((_) async => 'denied');

      final repo = await readied();

      expect(repo.readiness.value, const SandboxInitializationFailed('denied'));
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
    });
  });

  group('ancestors', () {
    test('are the directories above the read roots and the workspace, '
        'less the system trees', () async {
      when(() => guard.systemRoots).thenReturn(const [r'C:\Program Files']);

      await readied(r'D:\code\x');

      final inspected = verify(
        () => guard.unlistedAncestors(captureAny()),
      ).captured;
      expect(inspected.first, [..._ancestors, r'D:\', r'D:\code']);
    });

    test('are granted through the elevated helper before the walk', () async {
      when(
        () => guard.unlistedAncestors(any()),
      ).thenAnswer((_) async => const AncestorsUnlisted([r'C:\Users']));
      final order = <String>[];
      when(() => guard.grantAncestorListing(any())).thenAnswer((_) async {
        order.add('ancestors');
        return const AncestorsGranted();
      });
      when(
        () => guard.grantSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      ).thenAnswer((_) async {
        order.add('shared read');
        return null;
      });

      final repo = await readied();

      expect(repo.readiness.value, isA<SandboxReady>());
      expect(order, ['ancestors', 'shared read']);
      verify(() => guard.grantAncestorListing([r'C:\Users'])).called(1);
    });

    test('a declined prompt fails initialization before the walk', () async {
      when(
        () => guard.unlistedAncestors(any()),
      ).thenAnswer((_) async => const AncestorsUnlisted(_ancestors));
      when(
        () => guard.grantAncestorListing(any()),
      ).thenAnswer((_) async => const AncestorGrantDeclined());

      final repo = await readied();

      expect(
        repo.readiness.value,
        isA<SandboxInitializationFailed>().having(
          (r) => r.reason,
          'reason',
          contains('declined'),
        ),
      );
      verifyNever(
        () => guard.grantSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      );
      expect(load().read, isNull);
    });

    test('a failed grant carries its reason', () async {
      when(
        () => guard.unlistedAncestors(any()),
      ).thenAnswer((_) async => const AncestorsUnlisted(_ancestors));
      when(
        () => guard.grantAncestorListing(any()),
      ).thenAnswer((_) async => const AncestorGrantFailed('helper died'));

      final repo = await readied();

      expect(
        repo.readiness.value,
        const SandboxInitializationFailed('helper died'),
      );
    });

    test('an unreadable DACL fails initialization with its reason', () async {
      when(
        () => guard.unlistedAncestors(any()),
      ).thenAnswer((_) async => const AncestorInspectionFailed('unreadable'));

      final repo = await readied();

      expect(
        repo.readiness.value,
        const SandboxInitializationFailed('unreadable'),
      );
    });
  });

  group('shared read reconcile', () {
    test('grants the shared read once on a fresh store', () async {
      await readied();

      verify(
        () => guard.grantSharedRead(
          capabilitySid: 'S-cap',
          readRoots: [_home],
          holes: [r'C:\Users\cow\.ssh'],
        ),
      ).called(1);
      verifyNever(
        () => guard.reverseSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      );
      expect(load().read, desiredRead);
    });

    test('skips when the stored grant already matches', () async {
      store.save(const SandboxGrants(read: desiredRead));

      repository().adopt(_planned(_ws));
      await pumpEventQueue();

      verifyNever(
        () => guard.grantSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      );
    });

    test('reverses then regrants when the policy version bumps', () async {
      store.save(
        const SandboxGrants(
          read: SandboxReadGrant(
            capabilitySid: 'S-cap',
            readRoots: [_home, r'C:\old'],
            holes: [],
            policyVersion: 0,
          ),
        ),
      );

      await readied();

      verify(
        () => guard.reverseSharedRead(
          capabilitySid: 'S-cap',
          readRoots: [_home, r'C:\old'],
          holes: [],
        ),
      ).called(1);
      verify(
        () => guard.grantSharedRead(
          capabilitySid: 'S-cap',
          readRoots: [_home],
          holes: [r'C:\Users\cow\.ssh'],
        ),
      ).called(1);
      expect(load().read, desiredRead);
    });

    test('does not persist a grant that failed', () async {
      when(
        () => guard.grantSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      ).thenAnswer((_) async => 'denied');

      await readied();

      expect(load().read, isNull);
    });
  });

  group('session permissions', () {
    test('same workspace shares only baseline access', () async {
      final first = await readied();
      final owner = load().sessions.single;
      when(() => locks.trySession(owner.id)).thenReturn(null);
      final second = await readied();
      final peer = load().sessions.last;
      expect(peer.workspaceSid, owner.workspaceSid);
      expect(peer.profiles.single, isNot(owner.profiles.single));
      expect(await second.reset(), isA<ResetBlocked>());
      expect(second.readiness.value, isA<SandboxReady>());
      verifyNever(() => guard.releaseProfile(any()));
      await second.dispose();
      expect(load().sessions.single, owner);
      await first.dispose();
    });
    test('lost leases are collected before launching', () async {
      final abandoned = await readied();
      final previous = load().sessions.single;
      final replacement = await readied();
      verify(() => guard.releaseProfile(previous.profiles.single)).called(1);
      expect(load().sessions.single.id, isNot(previous.id));
      await replacement.dispose();
      await abandoned.dispose();
    });
    test(
      'journal precedes the worker and a rejected change rolls back',
      () async {
        final repo = await readied();
        final before = load();
        var recorded = false;
        when(() => guard.acquire(any(), plan: any(named: 'plan'))).thenAnswer((
          _,
        ) async {
          recorded = load().sessions.single.grants.single.path == _cargo;
          return const SandboxRefused('denied');
        });
        final result = await repo.acquire(_spec(_ws).withWriteGrants([_cargo]));
        expect(result, isA<SandboxRefused>());
        expect(recorded, isTrue);
        expect(load(), before);
        verify(() => guard.releaseGrant(any(), _cargo)).called(1);
        await repo.dispose();
      },
    );
    test(
      'fresh capability on reapproval, never sent to the elevated helper',
      () async {
        final repo = await readied();
        final wide = _spec(_ws).withWriteGrants([r'D:\cache']);
        await repo.acquire(wide);
        final original = load().sessions.single.grants.single;
        await repo.acquire(_spec(_ws));
        expect(load().sessions.single.grants, isEmpty);
        await repo.acquire(wide);
        expect(load().sessions.single.grants.single.sid, isNot(original.sid));
        verifyNever(() => guard.grantAncestorListing(any()));
        await repo.dispose();
      },
    );
    test('cleanup failure is retained for recovery', () async {
      final repo = await readied();
      when(
        () => guard.releaseProfile(any()),
      ).thenAnswer((_) async => const ReversalFailed('busy'));
      expect(await repo.dispose(), isA<PolicyRejected>());
      expect(load().sessions, hasLength(1));
      verify(() => guard.dispose()).called(1);
    });
    test('migrates legacy workspaces and expires unused cache', () async {
      store.save(
        SandboxGrants(
          read: desiredRead,
          workspaces: [
            SandboxWorkspaceEntry(
              workspaceRoot: _ws,
              profileName: 'legacy',
              containerSid: 'sid',
              lastSeen: _now,
              widenedRoots: const [_cargo],
            ),
          ],
          cache: [
            StoredCapability(
              path: _pubCache,
              identity: 'id',
              sid: 'old',
              lastSeen: _now.subtract(const Duration(days: 31)),
            ),
          ],
        ),
      );
      final repo = await readied();
      verify(
        () => guard.reverseWorkspace(
          profileName: 'legacy',
          workspaceRoot: _ws,
          widenedRoots: [_cargo],
        ),
      ).called(1);
      verify(() => guard.releaseGrant('old', _pubCache)).called(1);
      expect(load().workspaces, isEmpty);
      expect(load().cache.single.path, _ws);
      await repo.reset();
      expect(load(), const SandboxGrants());
      expect(repo.readiness.value, isA<SandboxAwaitingInitialization>());
      await repo.dispose();
    });
    test('failed job ownership cannot leave provisional access', () async {
      store.save(const SandboxGrants(read: desiredRead));
      when(() => guard.openJob(any())).thenReturn(false);
      final repo = await readied();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      expect(load(), const SandboxGrants(read: desiredRead));
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
      await repo.dispose();
    });

    test('a failed lease prevents all native changes', () async {
      store.save(const SandboxGrants(read: desiredRead));
      when(() => locks.trySession(any())).thenReturn(null);
      final repo = await readied();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verifyNever(() => guard.openJob(any()));
      expect(load().sessions, isEmpty);
      await repo.dispose();
    });

    test(
      'a missing capability refuses the launch before creating a job',
      () async {
        store.save(const SandboxGrants(read: desiredRead));
        when(() => guard.capabilitySid(any())).thenReturn(null);
        final repo = await readied();
        expect(repo.readiness.value, isA<SandboxInitializationFailed>());
        verifyNever(() => guard.openJob(any()));
        expect(load().cache, isEmpty);
        await repo.dispose();
      },
    );

    test('a changed workspace after provisioning cannot be used', () async {
      store.save(const SandboxGrants(read: desiredRead));
      when(() => guard.acquire(any(), plan: any(named: 'plan'))).thenAnswer((
        _,
      ) async {
        when(() => targets.resolve(_ws)).thenReturn(
          const AccessTarget(_ws, _ws, _ws, 'replacement'),
        );
        return SandboxAcquired(_FakeWindowsSandbox(), _enforcement);
      });
      final repo = await readied();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verify(() => guard.retireJob(any(), force: true)).called(1);
      verifyNever(() => guard.releaseGrant(any(), _ws));
      expect(load().cache.single.identity, 'id');
      await repo.dispose();
    });

    test(
      'previous setup is reversed before retrying an interrupted walk',
      () async {
        store.save(const SandboxGrants(pendingRead: desiredRead));
        final repo = await readied();
        verify(
          () => guard.reverseSharedRead(
            capabilitySid: 'S-cap',
            readRoots: desiredRead.readRoots,
            holes: desiredRead.holes,
          ),
        ).called(1);
        expect(load().pendingRead, isNull);
        expect(load().read, desiredRead);
        await repo.dispose();
      },
    );

    test('an unverified identity is rejected before provisioning', () async {
      store.save(const SandboxGrants(read: desiredRead));
      when(
        () => targets.resolve(_ws),
      ).thenReturn(const TargetUnavailable('denied'));
      final repo = await readied();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
      await repo.dispose();
    });

    test('a different target is never revoked during cleanup', () async {
      final repo = await readied();
      await repo.acquire(_spec(_ws).withWriteGrants([_cargo]));
      when(
        () => targets.resolve(_cargo),
      ).thenReturn(const AccessTarget(_cargo, _cargo, _cargo, 'replaced'));
      expect(await repo.dispose(), isA<PolicyRejected>());
      verifyNever(() => guard.releaseGrant(any(), _cargo));
      expect(load().sessions.single.grants.single.identity, 'id');
    });

    test('revocation waits for earlier jobs to finish', () async {
      final repo = await readied();
      await repo.acquire(_spec(_ws).withWriteGrants([_cargo]));
      final grant = load().sessions.single.grants.single;
      when(() => guard.retireJob(any(), force: false)).thenReturn(false);
      await repo.acquire(_spec(_ws));
      verifyNever(() => guard.releaseGrant(grant.sid, grant.path));
      when(() => guard.retireJob(any(), force: false)).thenReturn(true);
      await repo.acquire(_spec(_ws).copyWith(network: NetworkTier.none));
      verify(() => guard.releaseGrant(grant.sid, grant.path)).called(1);
      await repo.dispose();
    });

    test('failed deferred cleanup blocks launches and retries on disposal', () {
      fakeAsync((time) {
        store.save(const SandboxGrants(read: desiredRead));
        final repo = repository()
          ..configure(settings([_cargo], WriteGrantScope.persistent));
        time.flushMicrotasks();
        final grant = load().sessions.single.grants.single;
        when(() => guard.retireJob(any(), force: false)).thenReturn(false);
        repo.configure(settings([], WriteGrantScope.persistent));
        time.flushMicrotasks();
        verifyNever(() => guard.releaseGrant(grant.sid, _cargo));
        when(() => guard.retireJob(any(), force: false)).thenReturn(true);
        when(
          () => guard.releaseGrant(grant.sid, _cargo),
        ).thenAnswer((_) async => const ReversalFailed('busy'));
        time.elapse(const Duration(seconds: 2));
        verify(() => guard.releaseGrant(grant.sid, _cargo)).called(1);
        ConfinementDecision? decision;
        unawaited(
          repo.confine().then((value) {
            decision = value;
          }),
        );
        time.flushMicrotasks();
        expect(decision, isA<ConfinementRefused>());
        expect(load().sessions.single.grants.single, grant);
        when(
          () => guard.releaseGrant(grant.sid, _cargo),
        ).thenAnswer((_) async => const ReversalSucceeded());
        unawaited(repo.dispose());
        time.flushMicrotasks();
        expect(load().sessions, isEmpty);
      });
    });

    test('a damaged journal never provisions or overwrites storage', () async {
      final file = fs.file(store.file)
        ..createSync(recursive: true)
        ..writeAsStringSync('corrupt');
      final repo = await readied();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
      expect(file.readAsStringSync(), 'corrupt');
      await repo.dispose();
    });
  });
}
