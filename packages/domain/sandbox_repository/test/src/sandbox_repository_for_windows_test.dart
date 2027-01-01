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

class _Store extends Mock implements SandboxGrantStore {}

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
const _pubCache = r'C:\Users\cow\.pub-cache';
const _cargo = r'C:\Users\cow\.cargo';

SandboxPlanned _planned(String workspace) =>
    SandboxPlanned(spec: _spec(workspace));

SandboxSpec _spec(String workspace) => SandboxSpec(workspaceRoot: workspace);

void main() {
  setUpAll(() {
    registerFallbackValue(const SandboxGrants());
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
    when(() => guard.parentSid).thenReturn('S-parents');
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
    SandboxReadPolicy reads = policy,
    Duration staleAfter = const Duration(days: 30),
  }) => SandboxRepositoryForWindows(
    sandboxBackend: guard,
    locks: locks,
    targets: targets,
    store: store,
    bestieReadCapabilitySid: 'S-cap',
    readPolicy: reads,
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
    GrantScope scope,
  ) => SandboxPolicy(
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
  );

  test(
    'refuses a saved directory replaced while waiting for the Windows lock',
    () async {
      store.save(const SandboxGrants(read: desiredRead));
      final repo = repository();
      final lock = Completer<SandboxLease>();
      when(locks.transaction).thenAnswer((_) => lock.future);
      repo.configure(settings([_pubCache], GrantScope.persistent));
      await pumpEventQueue();
      when(() => targets.resolve(_pubCache)).thenReturn(
        const AccessTarget(_pubCache, _pubCache, _pubCache, 'changed'),
      );
      when(locks.transaction).thenAnswer((_) async => _Lease());
      lock.complete(_Lease());
      await pumpEventQueue();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verifyNever(() => guard.openJob(any()));
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
      expect(load().sessions, isEmpty);
      await repo.dispose();
    },
  );

  test(
    'an interrupted shared setup is journaled before apply and retryable',
    () async {
      const reads = SandboxReadPolicy(
        readRoots: [_home],
        holes: [],
        policyVersion: 2,
      );
      final repo = repository(reads: reads)..adopt(_planned(_ws));
      await pumpEventQueue();
      when(() => guard.inspectShared('S-cap', any(), any())).thenAnswer(
        (_) async => const [
          SharedPermission(_home, 'home', recursive: false, owned: false),
          SharedPermission(_cargo, 'cache', recursive: true, owned: true),
        ],
      );
      final removals = <List<SharedPermission>>[];
      var failOnce = true;
      when(
        () => guard.changeShared('S-cap', any(), remove: any(named: 'remove')),
      ).thenAnswer((call) async {
        final entries = call.positionalArguments[1] as List<SharedPermission>;
        if (call.namedArguments[#remove] == true) {
          removals.add(entries);
          return null;
        }
        expect(load().pendingRead, isNotNull);
        expect(load().shared.map((g) => g.owned), [false, true]);
        if (failOnce) {
          failOnce = false;
          return 'interrupted';
        }
        return null;
      });
      await repo.initialize();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      expect(load().pendingRead, isNotNull);
      await repo.initialize();
      expect(repo.readiness.value, isA<SandboxReady>());
      expect(load().pendingRead, isNull);
      expect(removals.single.first.path, _cargo);
      expect(removals.single.last.owned, isFalse);
      when(
        () => guard.changeShared('S-cap', any(), remove: true),
      ).thenAnswer((_) async => 'denied');
      expect(await repo.reset(), isA<PolicyRejected>());
      expect(load().shared, isNotEmpty);
      when(() => guard.changeShared('S-cap', any(), remove: true)).thenAnswer((
        call,
      ) async {
        removals.add(call.positionalArguments[1] as List<SharedPermission>);
        return null;
      });
      expect(await repo.reset(), isA<PolicyApplied>());
      expect(removals, hasLength(2));
      expect(load().shared, isEmpty);
      await repo.dispose();
    },
  );

  test('downgrading a write never reuses its capability for reading', () async {
    const path = r'C:\external';
    store.save(const SandboxGrants(read: desiredRead));
    final repo = repository()..configure(settings([path], GrantScope.session));
    await repo.readiness.firstWhere((state) => state is SandboxReady);
    final write = load().sessions.single.grants.single;
    expect(write.access, StoredAccess.modifyTree);
    repo.configure(settings([], GrantScope.session));
    await repo.confine();
    when(() => guard.acquire(any(), plan: any(named: 'plan'))).thenAnswer(
      (_) async => SandboxAcquired(
        _FakeWindowsSandbox(),
        _enforcement.copyWith(readableRoots: [path]),
      ),
    );
    final read = repo.evaluate(path, mode: AccessMode.read) as NeedsConsent;
    final candidate = await repo.prepareGrant(read) as GrantCandidate;
    expect(
      await repo.finishGrant(
        candidate,
        repo.validateGrant(candidate) ?? const PolicyApplied(),
      ),
      isA<PolicyApplied>(),
    );
    final granted = load().sessions.single.grants.single;
    expect(granted.access, StoredAccess.readTree);
    expect(granted.sid, isNot(write.sid));
    await repo.dispose();
  });

  for (final scope in GrantScope.values) {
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
      final candidate = await repo.prepareGrant(ask) as GrantCandidate;
      final refusal = repo.validateGrant(candidate);
      if (refusal == null && scope == GrantScope.persistent) {
        repo.configure(settings([_pubCache, candidate.target.path], scope));
      }
      final change = await repo.finishGrant(
        candidate,
        refusal ?? const PolicyApplied(),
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
        final repo = repository()..configure(settings([], GrantScope.session));
        await repo.readiness.firstWhere(
          (s) => s is SandboxAwaitingInitialization,
        );
        expect(repo.evaluate(_cargo), isA<AccessDenied>());
        repo
          ..skipInitialization()
          ..configure(settings([], GrantScope.session));
        expect(repo.readiness.value, isA<SandboxInitializationSkipped>());
        expect(repo.evaluate(_cargo), isA<AccessDenied>());
        expect(await repo.confine(), isA<ConfinementRefused>());
        expect(
          await repo.confine(),
          isA<ConfinementRefused>(),
        );
        verifyNever(() => guard.openJob(any()));
        await repo.initialize();
        expect(repo.readiness.value, isA<SandboxReady>());
        expect(await repo.confine(), isA<Confined>());
        await repo.dispose();
      },
    );

    test('launches wait for the latest policy after startup', () async {
      store.save(const SandboxGrants(read: desiredRead));
      final repo = repository()..configure(settings([], GrantScope.session));
      addTearDown(repo.dispose);
      await repo.readiness.firstWhere((state) => state is SandboxReady);
      final pending = Completer<SandboxAcquisition>();
      final restricted = _FakeWindowsSandbox();
      when(() => guard.acquire(any(), plan: any(named: 'plan'))).thenAnswer((
        call,
      ) async {
        final spec = call.positionalArguments.first as SandboxSpec;
        if (spec.writableRoots.contains(_cargo)) return pending.future;
        return SandboxAcquired(restricted, _enforcement);
      });

      repo.configure(settings([_cargo], GrantScope.session));
      final first = repo.confine();
      await repo.readiness.firstWhere((state) => state is SandboxProvisioning);
      final second = repo.confine();
      repo.configure(settings([], GrantScope.session));
      pending.complete(SandboxAcquired(_FakeWindowsSandbox(), _enforcement));
      for (final decision in await Future.wait([first, second])) {
        expect(
          decision,
          isA<Confined>().having((d) => d.sandbox, 'sandbox', same(restricted)),
        );
      }
    });

    test(
      'a failed replacement cannot launch with the revoked grant or fallback',
      () async {
        store.save(const SandboxGrants(read: desiredRead));
        final repo = repository()
          ..configure(settings([_cargo], GrantScope.session));
        addTearDown(repo.dispose);
        await repo.readiness.firstWhere((state) => state is SandboxReady);
        when(() => guard.acquire(any(), plan: any(named: 'plan'))).thenAnswer(
          (_) async => const SandboxUnavailable('replacement failed'),
        );
        repo.configure(
          settings([], GrantScope.session),
        );
        expect(await repo.confine(), isA<ConfinementRefused>());
        expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      },
    );

    test('tools refuse promptly and late provisioning cannot undo disable', () {
      fakeAsync((time) {
        store.save(const SandboxGrants(read: desiredRead));
        final pending = Completer<SandboxAcquisition>();
        when(
          () => guard.acquire(any(), plan: any(named: 'plan')),
        ).thenAnswer((_) => pending.future);
        final repo = repository()..configure(settings([], GrantScope.session));
        final seen = <SandboxReadiness>[];
        final subscription = repo.readiness.listen(seen.add);
        time.flushMicrotasks();
        expect(repo.readiness.value, isA<SandboxProvisioning>());
        expect(repo.evaluate(_cargo), isA<AccessDenied>());
        final decisions = <ConfinementDecision>[];
        unawaited(repo.confine().then(decisions.add));
        unawaited(
          repo.confine().then(decisions.add),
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

    test('a matching read grant is prepared', () async {
      store.save(const SandboxGrants(read: desiredRead));

      final repo = repository()..adopt(_planned(_ws));
      await pumpEventQueue();

      expect(repo.readiness.value, isA<SandboxReady>());
      verify(() => guard.acquire(any(), plan: any(named: 'plan'))).called(1);
    });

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

      expect(
        repo.readiness.value,
        const SandboxInitializationFailed(
          'denied',
          canRequestParentAccess: true,
        ),
      );
      verifyNever(() => guard.acquire(any(), plan: any(named: 'plan')));
    });
  });

  group('optional parent attributes', () {
    const parents = [r'C:\', r'C:\Users'];
    const missing = [r'C:\Users'];

    Future<SandboxRepositoryForWindows> start(
      AncestorInspection inspection, {
      AncestorGrantOutcome? outcome,
    }) async {
      when(() => guard.systemRoots).thenReturn(const []);
      when(
        () => guard.inspectAncestorAttributes(parents),
      ).thenAnswer((_) async => inspection);
      if (outcome != null) {
        when(
          () => guard.grantAncestorAttributes(
            missing,
            identities: any(named: 'identities'),
          ),
        ).thenAnswer((_) async => outcome);
      }
      final repo = repository()..adopt(_planned(_ws));
      addTearDown(repo.dispose);
      await pumpEventQueue();
      expect(repo.readiness.value, isA<SandboxAwaitingInitialization>());
      verifyNever(() => guard.inspectAncestorAttributes(any()));
      await repo.initialize(SandboxSetup.withParentAccess);
      return repo;
    }

    test(
      'declined reset leaves a working install and can be retried',
      () async {
        final repo = await start(
          const AncestorAttributesMissing(missing),
          outcome: const AncestorsGranted(),
        );
        final outcomes = <AncestorGrantOutcome>[
          const AncestorGrantDeclined(),
          const AncestorsGranted(),
        ];
        when(
          () => guard.grantAncestorAttributes(
            missing,
            identities: any(named: 'identities'),
            remove: true,
          ),
        ).thenAnswer((_) async => outcomes.removeAt(0));
        expect(load().parents.single.path, missing.single);
        expect(await repo.reset(), isA<ResetBlocked>());
        expect(load().resetting, isFalse);
        expect(load().parents, isNotEmpty);
        expect(repo.readiness.value, isA<SandboxReady>());
        expect(await repo.reset(), isA<PolicyApplied>());
        expect(load().parents, isEmpty);
        expect(load().read, isNull);
      },
    );

    test('unverified parents never reach the elevation helper', () async {
      when(
        () => targets.resolve(missing.single),
      ).thenReturn(const TargetUnavailable('denied'));
      final repo = await start(const AncestorAttributesMissing(missing));
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verifyNever(
        () => guard.grantAncestorAttributes(
          any(),
          identities: any(named: 'identities'),
        ),
      );
    });

    test('reset rejects a changed parent before ordinary cleanup', () async {
      final repo = await start(
        const AncestorAttributesMissing(missing),
        outcome: const AncestorsGranted(),
      );
      final before = load();
      when(
        () => targets.resolve(missing.single),
      ).thenReturn(const TargetUnavailable('gone'));
      expect(await repo.reset(), isA<PolicyRejected>());
      expect(load(), before);
    });

    test(
      'failed parent cleanup survives restart and blocks launches',
      () async {
        final repo = await start(
          const AncestorAttributesMissing(missing),
          outcome: const AncestorsGranted(),
        );
        when(
          () => guard.grantAncestorAttributes(
            missing,
            identities: any(named: 'identities'),
            remove: true,
          ),
        ).thenAnswer((_) async => const AncestorGrantFailed('partial'));
        expect(await repo.reset(), isA<PolicyRejected>());
        expect(load().resetting, isTrue);
        expect(load().parents, isNotEmpty);
        final next = repository()..adopt(_planned(_ws));
        addTearDown(next.dispose);
        await pumpEventQueue();
        expect(next.readiness.value, isA<SandboxInitializationFailed>());
        expect(await next.confine(), isA<ConfinementRefused>());
      },
    );

    test('standard setup remains usable after a declined upgrade', () async {
      final repo = await readied();
      addTearDown(repo.dispose);
      when(() => guard.systemRoots).thenReturn(const []);
      when(
        () => guard.inspectAncestorAttributes(parents),
      ).thenAnswer((_) async => const AncestorAttributesMissing(missing));
      when(
        () => guard.grantAncestorAttributes(
          missing,
          identities: any(named: 'identities'),
        ),
      ).thenAnswer((_) async => const AncestorGrantDeclined());
      expect(await repo.canAddParentAccess(), isTrue);
      await repo.initialize(SandboxSetup.withParentAccess);
      expect(repo.readiness.value, isA<SandboxReady>());
      expect(load().parents, isEmpty);
    });

    test('standard setup never inspects or elevates for parents', () async {
      final repo = await readied();
      addTearDown(repo.dispose);
      expect(repo.readiness.value, isA<SandboxReady>());
      verifyNever(() => guard.inspectAncestorAttributes(any()));
      verifyNever(
        () => guard.grantAncestorAttributes(
          any(),
          identities: any(named: 'identities'),
        ),
      );
    });

    test('only missing parent attributes are requested', () async {
      final repo = await start(
        const AncestorAttributesMissing(missing),
        outcome: const AncestorsGranted(),
      );
      expect(repo.readiness.value, isA<SandboxReady>());
      verify(
        () => guard.grantAncestorAttributes(
          missing,
          identities: any(named: 'identities'),
        ),
      ).called(1);
    });

    test('existing grants do not prompt for elevation', () async {
      final repo = await start(const AncestorAttributesGranted());
      expect(repo.readiness.value, isA<SandboxReady>());
      verifyNever(
        () => guard.grantAncestorAttributes(
          any(),
          identities: any(named: 'identities'),
        ),
      );
    });

    test('declining UAC lets the user retry without elevation', () async {
      final repo = await start(
        const AncestorAttributesMissing(missing),
        outcome: const AncestorGrantDeclined(),
      );
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      expect(await repo.confine(), isA<ConfinementRefused>());
      expect(load().read, isNull);
      await repo.initialize();
      expect(repo.readiness.value, isA<SandboxReady>());
      verify(
        () => guard.grantAncestorAttributes(
          any(),
          identities: any(named: 'identities'),
        ),
      ).called(1);
    });

    test('inspection failure prevents elevation', () async {
      final repo = await start(const AncestorInspectionFailed('unreadable'));
      expect(
        repo.readiness.value,
        const SandboxInitializationFailed(
          'unreadable',
          canRequestParentAccess: true,
        ),
      );
      verifyNever(
        () => guard.grantAncestorAttributes(
          any(),
          identities: any(named: 'identities'),
        ),
      );
    });

    test('helper failure leaves setup pending', () async {
      final repo = await start(
        const AncestorAttributesMissing(missing),
        outcome: const AncestorGrantFailed('failed'),
      );
      expect(
        repo.readiness.value,
        const SandboxInitializationFailed(
          'failed',
          canRequestParentAccess: true,
        ),
      );
      expect(load().read, isNull);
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
    test('a failed journal write prevents native changes', () async {
      final broken = _Store();
      when(broken.read).thenReturn(const StoreAbsent<SandboxGrants>());
      when(
        () => broken.save(any()),
      ).thenReturn(const StoreWriteFailed('disk full'));
      store = broken;
      final repo = await readied();
      expect(repo.readiness.value, isA<SandboxInitializationFailed>());
      verifyNever(() => guard.openJob(any()));
      verifyNever(
        () => guard.grantSharedRead(
          capabilitySid: any(named: 'capabilitySid'),
          readRoots: any(named: 'readRoots'),
          holes: any(named: 'holes'),
        ),
      );
      await repo.dispose();
    });

    test('a stale workspace remains available to a live peer', () async {
      final first = await readied();
      final owner = load().sessions.single;
      when(() => locks.trySession(owner.id)).thenReturn(null);
      final cached = load().cache.single.copyWith(
        lastSeen: _now.subtract(const Duration(days: 40)),
      );
      store.save(load().copyWith(cache: [cached]));
      final second = await readied(_cargo);
      expect(load().cache, contains(cached));
      verifyNever(() => guard.releaseGrant(owner.workspaceSid, _ws));
      await second.dispose();
      await first.dispose();
    });

    test(
      'file permissions never transfer to a replacement on cleanup',
      () async {
        const file = r'D:\notes';
        const original = AccessTarget(
          file,
          file,
          file,
          'id',
          kind: TargetKind.file,
        );
        when(() => targets.resolve(file)).thenReturn(original);
        final repo = await readied();
        final allowed = _spec(
          _ws,
        ).withReads(files: {file: 'id'}, directories: {});
        expect(await repo.acquire(allowed), isA<SandboxAcquired>());
        expect(
          load().sessions.single.grants.single.access,
          StoredAccess.readObject,
        );
        when(() => targets.resolve(file)).thenReturn(
          const AccessTarget(
            file,
            file,
            file,
            'replacement',
            kind: TargetKind.file,
          ),
        );
        expect(await repo.dispose(), isA<PolicyApplied>());
        verifyNever(() => guard.releaseGrant(any(), file));
      },
    );

    test('a file approval does not follow a directory substitution', () async {
      final repo = await readied();
      final stale = _spec(
        _ws,
      ).withReads(files: {_cargo: 'id'}, directories: {});
      expect(await repo.acquire(stale), isA<SandboxRefused>());
      expect(load().sessions.single.grants, isEmpty);
      await repo.dispose();
    });

    test(
      'a target swapped inside the journal lock fails revalidation',
      () async {
        store.save(const SandboxGrants(read: desiredRead));
        final repo = repository()..configure(settings([], GrantScope.session));
        await repo.readiness.firstWhere((s) => s is SandboxReady);
        when(locks.transaction).thenAnswer((_) async {
          when(
            () => targets.resolve(_ws),
          ).thenReturn(const TargetUnavailable('gone'));
          return _Lease();
        });
        final result = await repo.acquire(_spec(_ws).withWriteGrants([_cargo]));
        expect(result, isA<SandboxRefused>());
        expect(load().sessions.single.grants, isEmpty);
        await repo.dispose();
      },
    );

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
      'reapproving a write grant creates a fresh capability',
      () async {
        final repo = await readied();
        final wide = _spec(_ws).withWriteGrants([r'D:\cache']);
        await repo.acquire(wide);
        final original = load().sessions.single.grants.single;
        await repo.acquire(_spec(_ws));
        expect(load().sessions.single.grants, isEmpty);
        await repo.acquire(wide);
        expect(load().sessions.single.grants.single.sid, isNot(original.sid));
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
          ..configure(settings([_cargo], GrantScope.persistent));
        time.flushMicrotasks();
        final grant = load().sessions.single.grants.single;
        when(() => guard.retireJob(any(), force: false)).thenReturn(false);
        repo.configure(settings([], GrantScope.persistent));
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
