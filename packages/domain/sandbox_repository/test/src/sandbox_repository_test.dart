import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:process_host/process_host.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

class _MockTargets extends Mock implements SandboxTargets {}

class _MockSandboxBackend extends Mock implements SandboxBackend {}

class _FakeSandbox implements Sandbox {}

/// A host that may need one-time work: whether it is already [prepared],
/// and what [preparation] answers.
class _HostPreparingRepository extends SandboxRepository {
  _HostPreparingRepository(
    super.guard, {
    required this.prepared,
    required this.preparation,
  }) : super(preparesHost: true, targets: _MockTargets());

  bool prepared;
  Future<HostPreparation> preparation;
  Future<void> checking = Future.value();
  bool reclaimed = false;
  int resets = 0;

  @override
  Future<bool> hostPrepared(SandboxSpec spec) async {
    await checking;
    return prepared;
  }

  @override
  Future<HostPreparation> prepareHost(SandboxSpec spec) => preparation;

  @override
  Future<PolicyChange> reclaimHost() async {
    reclaimed = true;
    return const PolicyApplied();
  }

  @override
  Future<PolicyChange> resetHost() async {
    resets++;
    prepared = false;
    return const PolicyApplied();
  }
}

/// A host whose grants are never found in place, though there is nothing to
/// put there: it gates, and initializing walks straight through.
class _GatedRepository extends SandboxRepository {
  _GatedRepository(super.guard)
    : super(preparesHost: true, targets: _MockTargets());

  @override
  Future<bool> hostPrepared(SandboxSpec spec) async => false;
}

const _enforcement = SandboxEnforcement(
  enforced: {},
  network: NetworkConfined(NetworkTier.none),
  backend: 'test',
);

SandboxSpec _spec(String workspace) => SandboxSpec(workspaceRoot: workspace);

SandboxPlanned _planned(String workspace) =>
    SandboxPlanned(spec: _spec(workspace), failClosed: true);

void main() {
  setUpAll(() {
    registerFallbackValue(_spec('/'));
    registerFallbackValue(_FakeSandbox());
  });

  late _MockSandboxBackend guard;
  late SandboxRepository repository;

  setUp(() {
    guard = _MockSandboxBackend();
    repository = SandboxRepository(guard, targets: _MockTargets());
    when(() => guard.release(any())).thenAnswer((_) async {
      return;
    });
    when(() => guard.dispose()).thenAnswer((_) async {
      return;
    });
  });

  SandboxAcquired acquired([Sandbox? sandbox]) =>
      SandboxAcquired(sandbox ?? _FakeSandbox(), _enforcement);

  void whenAcquire(List<SandboxAcquisition> results) {
    when(
      () => guard.acquire(any()),
    ).thenAnswer((_) async => results.removeAt(0));
  }

  _HostPreparingRepository unprepared({
    Future<HostPreparation>? preparation,
  }) => _HostPreparingRepository(
    guard,
    prepared: false,
    preparation: preparation ?? Future.value(const HostPrepared()),
  );

  group('acquire', () {
    test('provisions once and reuses one confinement for one policy', () async {
      whenAcquire([acquired(), acquired()]);

      final first = await repository.acquire(_spec('/ws'));
      final second = await repository.acquire(_spec('/ws'));

      expect(first, same(second));
      verify(() => guard.acquire(any())).called(1);
    });

    test(
      'a changed policy releases the old confinement and provisions anew',
      () async {
        final old = _FakeSandbox();
        final fresh = _FakeSandbox();
        whenAcquire([acquired(old), acquired(fresh)]);

        await repository.acquire(_spec('/a'));
        await repository.acquire(_spec('/b'));
        await pumpEventQueue();

        verify(() => guard.acquire(any())).called(2);
        verify(() => guard.release(old)).called(1);
        verifyNever(() => guard.release(fresh));
      },
    );

    test(
      'a changed policy finishes the old release before provisioning anew, '
      'since both may name the same machine state',
      () async {
        final old = _FakeSandbox();
        final order = <String>[];
        final acquisitions = [acquired(old), acquired()];
        when(() => guard.acquire(any())).thenAnswer((_) async {
          order.add('acquire');
          return acquisitions.removeAt(0);
        });
        when(() => guard.release(any())).thenAnswer((_) async {
          order.add('release-started');
          await pumpEventQueue();
          order.add('release-finished');
          return;
        });

        await repository.acquire(_spec('/a'));
        await repository.acquire(_spec('/b'));

        expect(order, [
          'acquire',
          'release-started',
          'release-finished',
          'acquire',
        ]);
      },
    );

    test(
      'a failed acquisition is not cached, so the next command retries',
      () async {
        whenAcquire([const SandboxUnavailable('off'), acquired()]);

        final failed = await repository.acquire(_spec('/ws'));
        await pumpEventQueue();
        final retried = await repository.acquire(_spec('/ws'));

        expect(failed, isA<SandboxUnavailable>());
        expect(retried, isA<SandboxAcquired>());
        verify(() => guard.acquire(any())).called(2);
        verifyNever(() => guard.release(any()));
      },
    );
  });

  group('adopt on a prepared host', () {
    test(
      'provisions ahead so the first acquire does not re-provision',
      () async {
        whenAcquire([acquired()]);

        repository.adopt(_planned('/ws'));
        await pumpEventQueue();
        await repository.acquire(_spec('/ws'));

        verify(() => guard.acquire(any())).called(1);
      },
    );

    test(
      'moves from disabled to ready without asking the user',
      () async {
        whenAcquire([acquired()]);
        final seen = <SandboxReadiness>[];
        final sub = repository.readiness.listen(seen.add);

        repository.adopt(_planned('/ws'));
        await pumpEventQueue();

        expect(seen, [const SandboxDisabled(), const SandboxReady()]);
        await sub.cancel();
      },
    );

    test('reports failed provisioning', () async {
      whenAcquire([const SandboxUnavailable('off')]);

      repository.adopt(_planned('/ws'));
      await pumpEventQueue();

      expect(repository.readiness.value, isA<SandboxInitializationFailed>());
    });

    test('refuses to acquire while the host is being checked', () async {
      final checking = Completer<void>();
      final repository = _HostPreparingRepository(
        guard,
        prepared: true,
        preparation: Future.value(const HostPrepared()),
      )..checking = checking.future;
      whenAcquire([acquired()]);

      repository.adopt(_planned('/ws'));
      await pumpEventQueue();
      expect(repository.readiness.value, isA<SandboxPreparingHost>());
      expect(
        await repository.acquire(_spec('/ws')),
        isA<SandboxInitializing>(),
      );

      checking.complete();
      await pumpEventQueue();
      expect(repository.readiness.value, isA<SandboxReady>());
      expect(await repository.acquire(_spec('/ws')), isA<SandboxAcquired>());
      expect(repository.reclaimed, isTrue);
    });
  });

  group('adopt on a host awaiting its one-time grants', () {
    test('stops at the gate, provisioning nothing', () async {
      final repository = unprepared();
      whenAcquire([acquired()]);

      repository.adopt(_planned('/ws'));
      await pumpEventQueue();

      expect(repository.readiness.value, isA<SandboxAwaitingInitialization>());
      verifyNever(() => guard.acquire(any()));
      expect(
        await repository.acquire(_spec('/ws')),
        isA<SandboxInitializing>(),
      );
    });

    test('strict reads honor off but refuse an unavailable sandbox', () async {
      final repository = unprepared();
      expect(
        await repository.confine(requirePlannedSandbox: true),
        isA<Unconfined>(),
      );
      repository.adopt(SandboxPlanned(spec: _spec('/ws'), failClosed: false));
      expect(
        await repository.confine(requirePlannedSandbox: true),
        isA<ConfinementRefused>(),
      );
    });
    test('refuses a program until the host is initialized', () async {
      final repository = unprepared()..adopt(_planned('/ws'));
      await pumpEventQueue();

      final decision = await repository.confine();

      expect(
        decision,
        isA<ConfinementRefused>().having(
          (d) => d.reason,
          'reason',
          contains('requires one-time initialization'),
        ),
      );
    });

    test('initialize prepares, provisions, reclaims, and is ready', () async {
      final repository = unprepared();
      whenAcquire([acquired()]);
      repository.adopt(_planned('/ws'));
      await pumpEventQueue();
      expect(
        repository.readiness,
        emitsInOrder([
          isA<SandboxAwaitingInitialization>(),
          isA<SandboxPreparingHost>(),
          isA<SandboxProvisioning>(),
          isA<SandboxReady>(),
        ]),
      );

      await repository.initialize();

      expect(repository.readiness.value, isA<SandboxReady>());
      expect(repository.reclaimed, isTrue);
      expect(await repository.acquire(_spec('/ws')), isA<SandboxAcquired>());
      verify(() => guard.acquire(any())).called(1);
    });

    test('a declined preparation fails without provisioning', () async {
      final repository = unprepared(
        preparation: Future.value(const HostPreparationDeclined()),
      )..adopt(_planned('/ws'));
      await pumpEventQueue();

      await repository.initialize();

      expect(
        repository.readiness.value,
        isA<SandboxInitializationFailed>().having(
          (r) => r.reason,
          'reason',
          contains('declined'),
        ),
      );
      verifyNever(() => guard.acquire(any()));
      expect(repository.reclaimed, isFalse);
    });

    test('a failed preparation carries its reason to the gate', () async {
      final repository = unprepared(
        preparation: Future.value(const HostPreparationFailed('no acl')),
      )..adopt(_planned('/ws'));
      await pumpEventQueue();

      await repository.initialize();

      expect(
        repository.readiness.value,
        const SandboxInitializationFailed('no acl'),
      );
      final decision = await repository.confine();
      expect(
        decision,
        isA<ConfinementRefused>().having(
          (d) => d.reason,
          'reason',
          allOf(contains('no acl'), contains('try again')),
        ),
      );
    });

    test('initialize after a failure tries the whole thing again', () async {
      final repository = unprepared(
        preparation: Future.value(const HostPreparationFailed('no acl')),
      )..adopt(_planned('/ws'));
      await pumpEventQueue();
      await repository.initialize();
      whenAcquire([acquired()]);
      repository.preparation = Future.value(const HostPrepared());

      await repository.initialize();

      expect(repository.readiness.value, isA<SandboxReady>());
    });

    test(
      'a host with nothing to prepare initializes straight through',
      () async {
        final repository = _GatedRepository(guard);
        whenAcquire([acquired()]);
        repository.adopt(_planned('/ws'));
        await pumpEventQueue();
        expect(
          repository.readiness.value,
          isA<SandboxAwaitingInitialization>(),
        );

        await repository.initialize();

        expect(repository.readiness.value, isA<SandboxReady>());
        verify(() => guard.acquire(any())).called(1);
      },
    );

    test('initialize before adopt does nothing', () async {
      final repository = unprepared();

      await repository.initialize();

      expect(repository.readiness.value, isA<SandboxDisabled>());
      verifyNever(() => guard.acquire(any()));
    });

    test('initialize while already in flight does not start again', () async {
      final prepared = Completer<HostPreparation>();
      final repository = unprepared(preparation: prepared.future)
        ..adopt(_planned('/ws'));
      await pumpEventQueue();
      whenAcquire([acquired()]);
      final first = repository.initialize();
      await pumpEventQueue();

      final second = repository.initialize();

      prepared.complete(const HostPrepared());
      await Future.wait([first, second]);
      verify(() => guard.acquire(any())).called(1);
    });
  });

  group('reset', () {
    test(
      'releases the live confinement, resets the host, and starts over',
      () async {
        final sandbox = _FakeSandbox();
        final repository = _HostPreparingRepository(
          guard,
          prepared: true,
          preparation: Future.value(const HostPrepared()),
        );
        whenAcquire([acquired(sandbox), acquired()]);
        repository.adopt(_planned('/ws'));
        await pumpEventQueue();

        await repository.reset();

        verify(() => guard.release(sandbox)).called(1);
        expect(repository.resets, 1);
        expect(
          repository.readiness.value,
          isA<SandboxAwaitingInitialization>(),
        );
      },
    );

    test('on the default host releases and warms up again', () async {
      final sandbox = _FakeSandbox();
      whenAcquire([acquired(sandbox), acquired()]);
      repository.adopt(_planned('/ws'));
      await pumpEventQueue();

      await repository.reset();

      verify(() => guard.release(sandbox)).called(1);
      verify(() => guard.acquire(any())).called(2);
      expect(repository.readiness.value, isA<SandboxReady>());
    });

    test('before adopt only resets the host', () async {
      final repository = unprepared();

      await repository.reset();

      expect(repository.resets, 1);
      verifyNever(() => guard.release(any()));
    });
  });

  group('plan', () {
    test('skipping survives edits and retry uses the latest policy', () async {
      final host = unprepared()..adopt(_planned('/ws'));
      await pumpEventQueue();
      final next = SandboxPlanned(spec: _spec('/other'), failClosed: false);
      host
        ..skipInitialization()
        ..adopt(next);
      await pumpEventQueue();
      expect(host.readiness.value, isA<SandboxInitializationSkipped>());
      expect(await host.confine(), isA<ConfinementRefused>());
      verifyNever(() => guard.acquire(any()));
      whenAcquire([acquired()]);
      await host.initialize();
      expect(await host.confine(), isA<Confined>());
      verify(() => guard.acquire(next.spec)).called(1);
      await host.dispose();
    });

    test('turning off and back on allows a fresh setup decision', () async {
      final host = unprepared()..adopt(_planned('/ws'));
      await pumpEventQueue();
      host
        ..skipInitialization()
        ..adopt(const SandboxOff());
      expect(host.readiness.value, isA<SandboxDisabled>());
      expect(await host.confine(), isA<Unconfined>());
      host.adopt(_planned('/ws'));
      await pumpEventQueue();
      expect(host.readiness.value, isA<SandboxAwaitingInitialization>());
      await host.dispose();
    });

    test(
      'a launch waiting on provisioning uses the replacement sandbox',
      () async {
        final starting = Completer<SandboxAcquisition>();
        final fresh = _FakeSandbox();
        final first = _planned('/ws');
        final restricted = first.spec.copyWith(network: NetworkTier.none);
        when(
          () => guard.acquire(first.spec),
        ).thenAnswer((_) => starting.future);
        when(
          () => guard.acquire(restricted),
        ).thenAnswer((_) async => acquired(fresh));
        repository.adopt(first);
        await pumpEventQueue();
        final pending = repository.confine();
        repository.adopt(SandboxPlanned(spec: restricted, failClosed: true));
        starting.complete(acquired());
        expect((await pending as Confined).sandbox, same(fresh));
        expect((await repository.confine() as Confined).sandbox, same(fresh));
        verify(() => guard.acquire(restricted)).called(1);
      },
    );

    test(
      'a stricter failure policy applies to a pending acquisition',
      () async {
        final starting = Completer<SandboxAcquisition>();
        when(() => guard.acquire(any())).thenAnswer((_) => starting.future);
        repository.adopt(SandboxPlanned(spec: _spec('/ws'), failClosed: false));
        await pumpEventQueue();
        final pending = repository.confine();
        repository.adopt(_planned('/ws'));
        starting.complete(const SandboxUnavailable('no sandbox'));
        expect(await pending, isA<ConfinementRefused>());
      },
    );

    test(
      'coalesces changes while checking the host and skips stale work',
      () async {
        final checking = Completer<void>();
        final host = unprepared()
          ..prepared = true
          ..checking = checking.future;
        whenAcquire([acquired()]);
        final latest = _planned('/latest');
        host
          ..adopt(_planned('/old'))
          ..adopt(_planned('/intermediate'))
          ..adopt(latest);
        checking.complete();
        await pumpEventQueue();
        verify(() => guard.acquire(latest.spec)).called(1);
        verifyNever(() => guard.acquire(any()));
        expect(await host.confine(), isA<Confined>());
        host.adopt(const SandboxOff());
        expect(await host.confine(), isA<Unconfined>());
        expect(host.readiness.value, isA<SandboxDisabled>());
        await host.dispose();
      },
    );

    test(
      're-enabling during host preparation waits for the latest policy',
      () async {
        final preparing = Completer<HostPreparation>();
        final host = unprepared(preparation: preparing.future)
          ..adopt(_planned('/old'));
        await pumpEventQueue();
        final setup = host.initialize();
        host.adopt(const SandboxOff());
        expect(host.readiness.value, isA<SandboxDisabled>());
        expect(await host.confine(), isA<Unconfined>());
        final latest = _planned('/latest');
        host.adopt(latest);
        expect(host.readiness.value, isA<SandboxPreparingHost>());
        expect(await host.confine(), isA<ConfinementRefused>());
        host.prepared = true;
        whenAcquire([acquired()]);
        preparing.complete(const HostPrepared());
        await setup;
        expect(host.readiness.value, isA<SandboxReady>());
        verify(() => guard.acquire(latest.spec)).called(1);
        verifyNever(() => guard.acquire(any()));
        await host.dispose();
      },
    );

    test(
      'disabling during startup keeps the gate open and skips provisioning',
      () async {
        final host = unprepared()
          ..adopt(_planned('/ws'))
          ..adopt(const SandboxOff());
        await pumpEventQueue();
        expect(host.readiness.value, isA<SandboxDisabled>());
        expect(await host.confine(), isA<Unconfined>());
        verifyNever(() => guard.acquire(any()));
        await host.dispose();
      },
    );

    test('a failed safety check always refuses execution', () async {
      when(
        () => guard.acquire(any()),
      ).thenAnswer((_) async => const SandboxRefused('probe failed'));
      repository.adopt(SandboxPlanned(spec: _spec('/ws'), failClosed: false));
      expect(await repository.confine(), isA<ConfinementRefused>());
    });
    test(
      'refuses failed provisioning even with shell fallback enabled',
      () async {
        when(
          () => guard.acquire(any()),
        ).thenAnswer((_) async => const SandboxUnavailable('no sandbox'));
        repository.adopt(SandboxPlanned(spec: _spec('/ws'), failClosed: false));
        expect(
          await repository.confine(requirePlannedSandbox: true),
          isA<ConfinementRefused>(),
        );
        expect(await repository.confine(), isA<Unconfined>());
      },
    );
    test('is off until one is adopted, and warms nothing up', () async {
      expect(repository.plan, isA<SandboxOff>());

      repository.adopt(const SandboxOff());
      await pumpEventQueue();

      expect(repository.plan, isA<SandboxOff>());
      verifyNever(() => guard.acquire(any()));
    });

    test('holds the adopted plan', () async {
      whenAcquire([acquired()]);
      final planned = SandboxPlanned(spec: _spec('/ws'), failClosed: false);

      repository.adopt(planned);
      await pumpEventQueue();

      expect(repository.plan, same(planned));
    });
  });

  group('dispose', () {
    test('releases the live confinement', () async {
      final sandbox = _FakeSandbox();
      whenAcquire([acquired(sandbox)]);

      await repository.acquire(_spec('/ws'));
      await repository.dispose();

      verify(() => guard.release(sandbox)).called(1);
    });

    test('is a no-op when nothing is live', () async {
      await repository.dispose();

      verifyNever(() => guard.release(any()));
    });

    test('does not release a failed acquisition', () async {
      whenAcquire([const SandboxUnavailable('off')]);

      await repository.acquire(_spec('/ws'));
      await repository.dispose();

      verifyNever(() => guard.release(any()));
    });
  });
}
