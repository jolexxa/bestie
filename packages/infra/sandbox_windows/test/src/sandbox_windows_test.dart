import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:process_host/process_host.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:sandbox_windows/src/provision_protocol.dart';
import 'package:test/test.dart';
import 'package:win32_dart/win32_dart.dart'
    show
        Capabilities,
        ProcessJob,
        Sid,
        SidSucceeded,
        capabilityInternetClientSid;

class _Job extends Mock implements ProcessJob {}

class _Sid extends Mock implements Sid {}

class _Capabilities extends Mock implements Capabilities {}

class _MockWorker extends Mock implements SandboxWorker {}

class _ForeignSandbox implements Sandbox {}

const _sid = 'S-1-15-2-test';
const _cap = 'S-1-15-3-1024-cow';

void main() {
  late _MockWorker worker;
  late FileSystem fs;

  setUpAll(() {
    registerFallbackValue(
      const ApplyPlan(
        ProvisionPlan(
          profileName: '',
          jobName: 'job',
          grants: [],
          network: NetworkTier.none,
        ),
      ),
    );
  });

  setUp(() {
    worker = _MockWorker();
    fs = MemoryFileSystem();
    fs.directory('/ws').createSync(recursive: true);

    when(() => worker.send(any())).thenAnswer(
      (_) async => const ProvisionApplied(
        containerSid: _sid,
        tempDir: '/pkg/AC/Temp',
        network: NetworkConfined(NetworkTier.none),
        loopbackExempted: false,
      ),
    );
    when(() => worker.close()).thenAnswer((_) async {});
  });

  SandboxWindows adapter({
    List<String> systemRoots = const [],
    String? bestieReadCapabilitySid,
  }) => SandboxWindows(
    worker,
    bestieReadCapabilitySid: bestieReadCapabilitySid,
    fileSystem: fs,
    systemRoots: systemRoots,
  );

  SandboxSpec spec({
    List<String> readableRoots = const ['/ws'],
    List<String> writableRoots = const ['/ws'],
    NetworkTier network = NetworkTier.none,
  }) => SandboxSpec(
    workspaceRoot: '/ws',
    writableRoots: writableRoots,
    readableRoots: readableRoots,
    network: network,
  );

  Future<SandboxAcquisition> launch(SandboxWindows backend, SandboxSpec spec) =>
      backend.acquire(
        spec,
        plan: ProvisionPlan(
          jobName: 'job',
          profileName: 'profile',
          network: spec.network,
          grants: [
            for (final root in spec.writableRoots)
              PlanGrant(root, 'workspace', WindowsAccess.modifyTree),
          ],
        ),
      );

  Future<SandboxAcquired> acquire(SandboxWindows cg, SandboxSpec s) async =>
      await launch(cg, s) as SandboxAcquired;

  ProvisionPlan sentPlan() =>
      (verify(() => worker.send(captureAny())).captured.single as ApplyPlan)
          .plan;

  test('derives the requested trustee and closes its native SID', () {
    final capabilities = _Capabilities();
    final sid = _Sid();
    when(() => capabilities.sidFor('scope')).thenReturn(SidSucceeded(sid));
    when(sid.asString).thenReturn(_cap);
    final backend = SandboxWindows(worker, capabilities: capabilities);
    expect(backend.capabilitySid('scope'), _cap);
    verify(sid.close).called(1);
  });

  test('keeps busy jobs until forced retirement or shutdown', () async {
    final job = _Job();
    final next = _Job();
    when(() => job.idle).thenReturn(false);
    when(job.close).thenReturn(true);
    when(next.close).thenReturn(true);
    final backend = SandboxWindows(
      worker,
      createJob: (name) => switch (name) {
        'one' => job,
        'two' => next,
        _ => null,
      },
    );
    expect(backend.openJob('bad'), isFalse);
    expect(backend.openJob('one'), isTrue);
    expect(backend.openJob('one'), isFalse);
    expect(backend.retireJob('one', force: false), isFalse);
    verifyNever(job.close);
    expect(backend.retireJob('one', force: true), isTrue);
    expect(backend.retireJob('one', force: true), isTrue);
    expect(backend.openJob('two'), isTrue);
    await backend.dispose();
    verify(job.close).called(1);
    verify(next.close).called(1);
  });

  test(
    'preserves shared permission ownership and reports worker failures',
    () async {
      final backend = adapter();
      const entries = [
        SharedPermission('/ws', 'id', recursive: true, owned: false),
      ];
      Future<List<SharedPermission>> inspect() =>
          backend.inspectShared(_sid, ['/ws'], []);
      Future<String?> change() =>
          backend.changeShared(_sid, entries, remove: true);
      when(
        () => worker.send(any()),
      ).thenAnswer((_) async => const SharedReadApplied(entries));
      expect(await inspect(), entries);
      expect(await change(), isNull);
      when(() => worker.send(any())).thenAnswer(
        (_) async => const ProvisionFailedResponse(
          operation: 'inspect',
          reason: 'denied',
        ),
      );
      await expectLater(inspect(), throwsStateError);
      expect(await change(), 'inspect: denied');
      when(() => worker.send(any())).thenAnswer((_) async => const Reversed());
      await expectLater(inspect(), throwsStateError);
      expect(await change(), contains('unexpected'));
    },
  );

  test('only reports a path resolution hint for a matching denial', () async {
    final result = await acquire(adapter(), spec());
    final runtime = result.sandbox as SandboxRuntimeDiagnostics;
    expect(
      runtime.runtimeHint('GetFinalPathNameByHandle: error 5'),
      contains('AppContainer'),
    );
    expect(runtime.runtimeHint('Access is denied'), isNull);
  });

  test('refuses a missing workspace alias', () async {
    expect(
      await adapter().acquire(
        const SandboxSpec(workspaceRoot: '/gone', network: NetworkTier.none),
        plan: const ProvisionPlan(
          profileName: 'app',
          jobName: 'j',
          grants: [],
          network: NetworkTier.none,
        ),
      ),
      isA<SandboxRefused>(),
    );
  });

  test('reports the system roots it was given', () {
    expect(adapter(systemRoots: const ['/system']).systemRoots, ['/system']);
  });

  group('acquire', () {
    test('ancestor replies cannot authorize a launch', () async {
      for (final response in const <ProvisionResponse>[
        AncestorsInspected([]),
        AncestorGrantApplied(),
        AncestorGrantRefused(),
      ]) {
        when(() => worker.send(any())).thenAnswer((_) async => response);
        expect(await launch(adapter(), spec()), isA<SandboxRefused>());
      }
    });

    test('a response meant for another request fails the apply', () async {
      when(() => worker.send(any())).thenAnswer((_) async => const Reversed());

      expect(
        await launch(adapter(), spec()),
        isA<SandboxRefused>().having(
          (f) => f.reason,
          'reason',
          contains('unexpected'),
        ),
      );
    });

    test('sends a plan and reports AppContainer enforcement', () async {
      final result = await acquire(adapter(), spec());

      expect(result.enforcement.backend, 'AppContainer');
      expect(result.enforcement.enforced, {
        SandboxCapability.filesystemRead,
        SandboxCapability.filesystemWrite,
      });
      expect((result.sandbox as WindowsSandbox).containerSid, _sid);
    });

    test('does not apply missing or unapproved capabilities', () async {
      fs.directory('/other').createSync();
      for (final grants in [
        const <PlanGrant>[],
        for (final mode in WindowsAccess.values)
          [
            const PlanGrant('/ws', _sid, WindowsAccess.modifyTree),
            PlanGrant('/other', _cap, mode),
          ],
      ]) {
        expect(
          await adapter().acquire(
            spec(),
            plan: ProvisionPlan(
              profileName: 'test',
              jobName: 'job',
              network: NetworkTier.none,
              grants: grants,
            ),
          ),
          isA<SandboxRefused>(),
        );
      }
      verifyNever(() => worker.send(any()));
    });

    test('plans a write grant for the workspace', () async {
      await acquire(adapter(), spec());

      final grant = sentPlan().grants.singleWhere((g) => g.path == '/ws');
      expect(grant.access, WindowsAccess.modifyTree);
    });

    test('plans no read grants — reads are the shared grant', () async {
      fs.directory('/opt').createSync(recursive: true);

      await acquire(adapter(), spec(readableRoots: const ['/ws', '/opt']));

      expect(sentPlan().grants.map((g) => g.path), ['/ws']);
    });

    test('refuses a write grant that cannot be applied', () async {
      fs.directory('/system/out').createSync(recursive: true);
      for (final root in ['/system/out', '/gone']) {
        final result = await launch(
          adapter(
            systemRoots: const ['/system'],
          ),
          spec(writableRoots: ['/ws', root]),
        );
        expect(result, isA<SandboxRefused>());
      }
      verifyNever(() => worker.send(any()));
    });

    test('a sibling with a common prefix is outside system roots', () async {
      fs.directory('/system-cache').createSync();
      await acquire(
        adapter(systemRoots: const ['/system']),
        spec(writableRoots: const ['/ws', '/system-cache']),
      );
      expect(sentPlan().grants.map((g) => g.path), contains('/system-cache'));
    });

    test('carries the requested network tier into the plan', () async {
      await acquire(adapter(), spec(network: NetworkTier.all));

      expect(sentPlan().network, NetworkTier.all);
    });

    test(
      'hands the child the container temp and reports it writable',
      () async {
        final result = await acquire(adapter(), spec());

        expect((result.sandbox as WindowsSandbox).tempDir, '/pkg/AC/Temp');
        expect(result.enforcement.writableRoots, contains('/pkg/AC/Temp'));
      },
    );

    test("reflects the worker's network result into enforcement", () async {
      when(() => worker.send(any())).thenAnswer(
        (_) async => const ProvisionApplied(
          containerSid: _sid,
          tempDir: '/pkg/AC/Temp',
          network: NetworkPartiallyConfined(
            NetworkTier.all,
            'loopback',
            'localhost needs Developer Mode',
          ),
          loopbackExempted: false,
        ),
      );

      final result = await acquire(adapter(), spec(network: NetworkTier.all));

      expect(result.enforcement.network, isA<NetworkPartiallyConfined>());
    });

    test('the all tier carries the InternetClient capability', () async {
      final result = await acquire(adapter(), spec(network: NetworkTier.all));

      expect((result.sandbox as WindowsSandbox).capabilitySids, [
        'workspace',
        capabilityInternetClientSid,
      ]);
    });

    test(
      'without a bestie-read capability, none still carries its workspace',
      () async {
        final none = await acquire(adapter(), spec());

        expect((none.sandbox as WindowsSandbox).capabilitySids, ['workspace']);
      },
    );

    test('every tier carries the bestie-read capability when set', () async {
      final cg = adapter(bestieReadCapabilitySid: _cap);

      final none = await acquire(cg, spec());
      expect((none.sandbox as WindowsSandbox).capabilitySids, [
        _cap,
        'workspace',
      ]);

      final all = await launch(cg, spec(network: NetworkTier.all));
      expect((all as SandboxAcquired).sandbox, isA<WindowsSandbox>());
      expect((all.sandbox as WindowsSandbox).capabilitySids, [
        _cap,
        'workspace',
        capabilityInternetClientSid,
      ]);
    });

    test('a worker failure refuses even with fallback', () async {
      when(() => worker.send(any())).thenAnswer(
        (_) async => const ProvisionFailedResponse(
          operation: 'grant /ws',
          reason: 'denied',
        ),
      );

      expect(await launch(adapter(), spec()), isA<SandboxRefused>());
    });
  });

  group('release', () {
    test('reverses nothing — grants persist for the startup GC', () async {
      final cg = adapter();
      final result = await acquire(cg, spec());

      await cg.release(result.sandbox);

      verify(() => worker.send(any())).called(1); // only the acquire
    });

    test('is a no-op for a foreign sandbox', () async {
      await adapter().release(_ForeignSandbox());

      verifyNever(() => worker.send(any()));
    });
  });

  group('shared read', () {
    test(
      'grants the present roots and holes, mapping applied to null',
      () async {
        fs.directory('/home').createSync();
        fs.directory('/home/.ssh').createSync();
        when(
          () => worker.send(any()),
        ).thenAnswer((_) async => const SharedReadApplied());

        final reason = await adapter().grantSharedRead(
          capabilitySid: _cap,
          readRoots: const ['/home'],
          holes: const ['/home/.ssh'],
        );

        expect(reason, isNull);
        final sent =
            verify(() => worker.send(captureAny())).captured.single
                as GrantSharedRead;
        expect(sent.capabilitySid, _cap);
        expect(sent.readRoots, ['/home']);
        expect(sent.holes, ['/home/.ssh']);
      },
    );

    test('retains future holes and skips absent roots', () async {
      fs.directory('/home').createSync();
      when(
        () => worker.send(any()),
      ).thenAnswer((_) async => const SharedReadApplied());

      await adapter().grantSharedRead(
        capabilitySid: _cap,
        readRoots: const ['/home', '/gone'],
        holes: const ['/home/.ssh'],
      );

      final sent =
          verify(() => worker.send(captureAny())).captured.single
              as GrantSharedRead;
      expect(sent.readRoots, ['/home']);
      expect(sent.holes, ['/home/.ssh']);
    });

    test('maps a failure response to its reason', () async {
      when(() => worker.send(any())).thenAnswer(
        (_) async => const ProvisionFailedResponse(
          operation: 'shared read /home',
          reason: 'denied',
        ),
      );

      final reason = await adapter().grantSharedRead(
        capabilitySid: _cap,
        readRoots: const ['/home'],
        holes: const [],
      );

      expect(reason, contains('denied'));
    });

    test('reverse sends a ReverseSharedRead', () async {
      fs.directory('/home').createSync();
      fs.directory('/home/.ssh').createSync();
      when(() => worker.send(any())).thenAnswer((_) async => const Reversed());

      await adapter().reverseSharedRead(
        capabilitySid: _cap,
        readRoots: const ['/home'],
        holes: const ['/home/.ssh'],
      );

      expect(
        verify(() => worker.send(captureAny())).captured.single,
        isA<ReverseSharedRead>()
            .having((r) => r.readRoots, 'readRoots', ['/home'])
            .having((r) => r.holes, 'holes', ['/home/.ssh']),
      );
    });
  });

  group('ancestors', () {
    const ancestors = [r'C:\', r'C:\Users'];

    SandboxWindows withHelper() => SandboxWindows(
      worker,
      parentSid: _cap,
      bestieReadCapabilitySid: _cap,
      helperExecutable: r'C:\dart.exe',
      helperArguments: const ['run', r'C:\bestie.dart'],
      fileSystem: fs,
      systemRoots: const [],
    );

    test('need no inspection without a capability', () async {
      expect(
        await adapter().inspectAncestorAttributes(ancestors),
        isA<AncestorAttributesGranted>(),
      );
      verifyNever(() => worker.send(any()));
    });

    test('an empty set needs no inspection', () async {
      expect(
        await withHelper().inspectAncestorAttributes(const []),
        isA<AncestorAttributesGranted>(),
      );
      verifyNever(() => worker.send(any()));
    });

    test('inspection reports missing attribute access', () async {
      when(
        () => worker.send(any()),
      ).thenAnswer((_) async => const AncestorsInspected([r'C:\Users']));

      final inspection = await withHelper().inspectAncestorAttributes(
        ancestors,
      );

      expect(
        inspection,
        isA<AncestorAttributesMissing>().having(
          (i) => i.missing,
          'missing',
          [r'C:\Users'],
        ),
      );
      expect(
        verify(() => worker.send(captureAny())).captured.single,
        isA<InspectAncestors>()
            .having((r) => r.capabilitySid, 'capabilitySid', _cap)
            .having((r) => r.paths, 'paths', ancestors),
      );
    });

    test('inspection confirms all attribute grants', () async {
      when(
        () => worker.send(any()),
      ).thenAnswer((_) async => const AncestorsInspected([]));

      expect(
        await withHelper().inspectAncestorAttributes(ancestors),
        isA<AncestorAttributesGranted>(),
      );
    });

    test('inspection maps a worker failure to its reason', () async {
      when(() => worker.send(any())).thenAnswer(
        (_) async => const ProvisionFailedResponse(
          operation: 'worker',
          reason: 'gone',
        ),
      );

      final inspection = await withHelper().inspectAncestorAttributes(
        ancestors,
      );

      expect(
        inspection,
        isA<AncestorInspectionFailed>().having(
          (i) => i.reason,
          'reason',
          contains('gone'),
        ),
      );
    });

    test('granting sends the helper executable to the worker', () async {
      when(
        () => worker.send(any()),
      ).thenAnswer((_) async => const AncestorGrantApplied());

      final outcome = await withHelper().grantAncestorAttributes(ancestors);

      expect(outcome, isA<AncestorsGranted>());
      expect(
        verify(() => worker.send(captureAny())).captured.single,
        isA<GrantAncestors>()
            .having((r) => r.executable, 'executable', r'C:\dart.exe')
            .having((r) => r.leadingArguments, 'leadingArguments', [
              'run',
              r'C:\bestie.dart',
            ])
            .having((r) => r.paths, 'paths', ancestors),
      );
    });

    test('granting reports a declined prompt', () async {
      when(
        () => worker.send(any()),
      ).thenAnswer((_) async => const AncestorGrantRefused());

      expect(
        await withHelper().grantAncestorAttributes(ancestors),
        isA<AncestorGrantDeclined>(),
      );
    });

    test('granting maps a worker failure to its reason', () async {
      when(() => worker.send(any())).thenAnswer(
        (_) async => const ProvisionFailedResponse(
          operation: 'elevate',
          reason: 'no shell',
        ),
      );

      final outcome = await withHelper().grantAncestorAttributes(ancestors);

      expect(
        outcome,
        isA<AncestorGrantFailed>().having(
          (o) => o.reason,
          'reason',
          'elevate: no shell',
        ),
      );
    });

    test('granting fails without a helper, asking nothing', () async {
      expect(
        await adapter(
          bestieReadCapabilitySid: _cap,
        ).grantAncestorAttributes(ancestors),
        isA<AncestorGrantFailed>(),
      );
      verifyNever(() => worker.send(any()));
    });
  });

  group('reverse workspace', () {
    test('sends a ReverseWorkspace for the profile and roots', () async {
      when(() => worker.send(any())).thenAnswer((_) async => const Reversed());

      await adapter().reverseWorkspace(
        profileName: 'bestie.sandbox.abc',
        workspaceRoot: '/ws',
        widenedRoots: const ['/home/.pub-cache'],
      );

      expect(
        verify(() => worker.send(captureAny())).captured.single,
        isA<ReverseWorkspace>()
            .having((r) => r.profileName, 'profileName', 'bestie.sandbox.abc')
            .having((r) => r.workspaceRoot, 'workspaceRoot', '/ws')
            .having((r) => r.widenedRoots, 'widenedRoots', [
              '/home/.pub-cache',
            ]),
      );
    });
  });

  test('a missing session refuses without a worker call', () async {
    expect(await adapter().acquire(spec()), isA<SandboxRefused>());
    verifyNever(() => worker.send(any()));
  });
  test('cleanup treats failures and unexpected replies as errors', () async {
    for (final response in [
      const ProvisionFailedResponse(operation: 'cleanup', reason: 'busy'),
      const SharedReadApplied(),
    ]) {
      when(() => worker.send(any())).thenAnswer((_) async => response);
      expect(await adapter().releaseProfile('test'), isA<ReversalFailed>());
      expect(
        await adapter().releaseGrant('sid', '/file'),
        isA<ReversalFailed>(),
      );
    }
  });

  group('dispose', () {
    test('closes the worker', () async {
      await adapter().dispose();

      verify(() => worker.close()).called(1);
    });
  });
}
