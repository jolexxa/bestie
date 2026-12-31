import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_windows/src/ancestor_grant_helper.dart';
import 'package:sandbox_windows/src/provision_protocol.dart';
import 'package:sandbox_windows/src/windows_elevator.dart';
import 'package:sandbox_windows/src/windows_provision_command_handler.dart';
import 'package:sandbox_windows/src/windows_provisioner.dart';
import 'package:test/test.dart';
import 'package:win32_dart/win32_dart.dart'
    show NO_INHERITANCE, fileReadAttributes;

class _MockProvisioner extends Mock implements WindowsProvisioner {}

class _MockElevator extends Mock implements WindowsElevator {}

const _sid = 'S-1-15-2-test';
const _cap = 'S-1-15-3-1024-cow';
const _folder = r'C:\Users\cow\AppData\Local\Packages\bestie.sandbox.test';
const _tempDir =
    r'C:\Users\cow\AppData\Local\Packages\bestie.sandbox.test\AC\Temp';

void main() {
  late _MockProvisioner provisioner;
  late _MockElevator elevator;
  late FileSystem fs;

  const workspace = PlanGrant('/ws', _cap, WindowsAccess.modifyTree);
  setUpAll(() => registerFallbackValue(workspace));
  setUp(() {
    provisioner = _MockProvisioner();
    elevator = _MockElevator();
    fs = MemoryFileSystem(style: FileSystemStyle.windows);
    when(
      () => provisioner.provision(any()),
    ).thenReturn(
      const ProvisionSucceeded(_sid, folder: _folder, created: true),
    );
    final granted = <PlanGrant>{};
    when(() => provisioner.grant(any())).thenAnswer((c) {
      granted.add(c.positionalArguments.first as PlanGrant);
      return null;
    });
    when(() => provisioner.holds(any())).thenAnswer(
      (c) => granted.contains(c.positionalArguments.first)
          ? const GrantHeld()
          : const GrantMissing(),
    );
    when(
      () => provisioner.grantCapability(
        capabilitySid: any(named: 'capabilitySid'),
        path: any(named: 'path'),
      ),
    ).thenReturn(null);

    when(
      () => provisioner.holdsCapability(
        capabilitySid: any(named: 'capabilitySid'),
        path: any(named: 'path'),
        inheritance: any(named: 'inheritance'),
      ),
    ).thenReturn(const GrantHeld());
    when(
      () => provisioner.addLoopback(any()),
    ).thenReturn(const LoopbackApplied());
  });

  WindowsProvisionCommandHandler handler() => WindowsProvisionCommandHandler(
    provisioner: provisioner,
    elevator: elevator,
    fileSystem: fs,
  );

  ProvisionPlan plan({
    List<PlanGrant> grants = const [workspace],
    NetworkTier network = NetworkTier.none,
  }) => ProvisionPlan(
    profileName: 'bestie.sandbox.test',
    grants: grants,
    jobName: 'job',
    network: network,
  );

  Future<ProvisionResponse> apply(
    WindowsProvisionCommandHandler h,
    ProvisionPlan p,
  ) async => h.call(ApplyPlan(p));

  group('apply', () {
    test('provisions, grants, and returns Applied', () async {
      final response = await apply(handler(), plan());

      expect(
        response,
        isA<ProvisionApplied>().having((r) => r.containerSid, 'sid', _sid),
      );
      verify(() => provisioner.provision('bestie.sandbox.test')).called(1);
      verify(
        () => provisioner.grant(workspace),
      ).called(1);
    });

    test(
      'an empty grant list still provisions and reconciles network',
      () async {
        final response = await apply(handler(), plan(grants: const []));

        expect(response, isA<ProvisionApplied>());
        verifyNever(
          () => provisioner.grant(any()),
        );
      },
    );

    test(
      'creates the container temp inside its profile and reports it',
      () async {
        final response = await apply(handler(), plan());

        expect(
          response,
          isA<ProvisionApplied>().having((r) => r.tempDir, 'tempDir', _tempDir),
        );
        expect(fs.directory(_tempDir).existsSync(), isTrue);
      },
    );

    test('a temp that cannot be created tears the profile down', () async {
      // A file squatting where the folder must go makes creation fail.
      fs.file(fs.path.join(_folder, 'AC')).createSync(recursive: true);

      final response = await apply(handler(), plan());

      expect(
        response,
        isA<ProvisionFailedResponse>().having(
          (r) => r.operation,
          'operation',
          startsWith('temp '),
        ),
      );
      verify(() => provisioner.dispose(_sid)).called(1);
      verifyNever(
        () => provisioner.grant(any()),
      );
    });

    test('a provision failure applies nothing', () async {
      when(
        () => provisioner.provision(any()),
      ).thenReturn(const ProvisionFailed('nope'));

      final response = await apply(handler(), plan());

      expect(response, isA<ProvisionFailedResponse>());
      verifyNever(
        () => provisioner.grant(any()),
      );
    });

    test('a grant failure tears down what was provisioned', () async {
      when(
        () => provisioner.grant(any()),
      ).thenReturn('access denied');

      final response = await apply(handler(), plan());

      expect(response, isA<ProvisionFailedResponse>());
      verify(() => provisioner.dispose(_sid)).called(1);
    });

    test('skips a grant the DACL already holds', () async {
      when(
        () => provisioner.holds(any()),
      ).thenReturn(const GrantHeld());

      final response = await apply(handler(), plan());

      expect(response, isA<ProvisionApplied>());
      verifyNever(
        () => provisioner.grant(any()),
      );
    });

    test('re-applies a grant the DACL has lost', () async {
      final response = await apply(handler(), plan());

      expect(response, isA<ProvisionApplied>());
      verify(() => provisioner.holds(workspace)).called(2);
      verify(
        () => provisioner.grant(workspace),
      ).called(1);
    });

    test('an inspection failure tears down what was provisioned', () async {
      when(
        () => provisioner.holds(any()),
      ).thenReturn(const GrantInspectionFailed('unreadable'));

      final response = await apply(handler(), plan());

      expect(
        response,
        isA<ProvisionFailedResponse>()
            .having((r) => r.operation, 'operation', 'inspect /ws')
            .having((r) => r.reason, 'reason', 'unreadable'),
      );
      verify(() => provisioner.dispose(_sid)).called(1);
      verifyNever(
        () => provisioner.grant(any()),
      );
    });

    test('never deletes an existing profile on rollback', () async {
      when(
        () => provisioner.provision(any()),
      ).thenReturn(const ProvisionSucceeded(_sid, folder: _folder));
      when(
        () => provisioner.grant(workspace),
      ).thenReturn('denied');
      expect(await apply(handler(), plan()), isA<ProvisionFailedResponse>());
      verifyNever(() => provisioner.dispose(any()));
    });

    test('a later failure revokes only what this call granted', () async {
      const held = PlanGrant('/held', 'held', WindowsAccess.readTree);
      const broken = PlanGrant('/broken', 'broken', WindowsAccess.readFile);
      when(() => provisioner.holds(held)).thenReturn(const GrantHeld());
      when(() => provisioner.grant(broken)).thenReturn('denied');
      final response = await apply(
        handler(),
        plan(grants: const [held, workspace, broken]),
      );
      expect(response, isA<ProvisionFailedResponse>());
      verify(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: '/ws'),
      ).called(1);
      verifyNever(
        () =>
            provisioner.revokeCapability(capabilitySid: 'held', path: '/held'),
      );
    });
  });

  group('network', () {
    Future<ProvisionApplied> applyTier(NetworkTier tier) async =>
        await apply(handler(), plan(network: tier)) as ProvisionApplied;

    test('none never touches the loopback exemption', () async {
      final response = await applyTier(NetworkTier.none);

      expect(response.network, isA<NetworkConfined>());
      expect(response.loopbackExempted, isFalse);
      verifyNever(() => provisioner.addLoopback(any()));
    });

    test('local with Developer Mode is confined and exempted', () async {
      final response = await applyTier(NetworkTier.local);

      expect(
        response.network,
        isA<NetworkConfined>().having((n) => n.tier, 'tier', NetworkTier.local),
      );
      expect(response.loopbackExempted, isTrue);
    });

    test('all with Developer Mode is confined and exempted', () async {
      final response = await applyTier(NetworkTier.all);

      expect(
        response.network,
        isA<NetworkConfined>().having((n) => n.tier, 'tier', NetworkTier.all),
      );
      expect(response.loopbackExempted, isTrue);
    });

    test('local without Developer Mode is ineligible', () async {
      when(
        () => provisioner.addLoopback(any()),
      ).thenReturn(const LoopbackDeveloperModeOff());

      final response = await applyTier(NetworkTier.local);

      expect(response.network, isA<NetworkIneligibleForConfinement>());
      expect(response.loopbackExempted, isFalse);
    });

    test('all without Developer Mode keeps internet, loses loopback', () async {
      when(
        () => provisioner.addLoopback(any()),
      ).thenReturn(const LoopbackDeveloperModeOff());

      final response = await applyTier(NetworkTier.all);

      expect(response.network, isA<NetworkPartiallyConfined>());
      expect(response.loopbackExempted, isFalse);
    });

    test('a loopback failure degrades local to ineligible', () async {
      when(
        () => provisioner.addLoopback(any()),
      ).thenReturn(const LoopbackFailed('boom'));

      final response = await applyTier(NetworkTier.local);

      expect(response.network, isA<NetworkIneligibleForConfinement>());
    });

    test('a loopback failure degrades all to partially confined', () async {
      when(
        () => provisioner.addLoopback(any()),
      ).thenReturn(const LoopbackFailed('boom'));

      final response = await applyTier(NetworkTier.all);

      expect(response.network, isA<NetworkPartiallyConfined>());
    });
  });

  group('shared read', () {
    setUp(() {
      fs = MemoryFileSystem();
      fs.directory('/home').createSync();
      fs.directory('/opt/bin').createSync(recursive: true);
    });
    GrantSharedRead grant({
      List<String> readRoots = const ['/home'],
      List<String> holes = const [],
    }) => GrantSharedRead(
      capabilitySid: _cap,
      readRoots: readRoots,
      holes: holes,
    );

    test('inspection requires both identity and a readable DACL', () async {
      const inspect = GrantSharedRead(
        capabilitySid: _cap,
        readRoots: ['/home'],
        holes: [],
        inspect: true,
      );
      Future<ProvisionResponse> read(String? id) async =>
          WindowsProvisionCommandHandler(
            provisioner: provisioner,
            fileSystem: fs,
            identity: (_) => id,
          ).call(inspect);
      expect(await read(null), isA<ProvisionFailedResponse>());
      when(
        () => provisioner.holdsCapability(
          capabilitySid: _cap,
          path: '/home',
          exact: true,
          rights: any(named: 'rights'),
          inheritance: any(named: 'inheritance'),
        ),
      ).thenReturn(const GrantInspectionFailed('denied'));
      expect(await read('id'), isA<ProvisionFailedResponse>());
    });

    test(
      'a failed or ineffective change cannot finalize the journal',
      () async {
        const change = ChangeShared(_cap, [
          SharedPermission('/home', 'id', recursive: true, owned: true),
        ], remove: false);
        final worker = WindowsProvisionCommandHandler(
          provisioner: provisioner,
          fileSystem: fs,
          identity: (_) => 'id',
        );
        when(
          () => provisioner.holdsCapability(
            capabilitySid: _cap,
            path: '/home',
            exact: true,
            rights: any(named: 'rights'),
            inheritance: any(named: 'inheritance'),
          ),
        ).thenReturn(const GrantMissing());
        String? add() => provisioner.grantCapability(
          capabilitySid: _cap,
          path: '/home',
          rights: any(named: 'rights'),
          inheritance: any(named: 'inheritance'),
        );
        when(add).thenReturn('denied');
        expect(
          await worker.call(change),
          isA<ProvisionFailedResponse>().having(
            (r) => r.reason,
            'reason',
            'denied',
          ),
        );
        when(add).thenReturn(null);
        expect(
          await worker.call(change),
          isA<ProvisionFailedResponse>().having(
            (r) => r.reason,
            'reason',
            contains('verify'),
          ),
        );
      },
    );

    test('cleanup stops on an unreadable ACL or a refused revoke', () async {
      const shared = ReverseSharedRead(
        capabilitySid: _cap,
        readRoots: ['/home'],
        holes: [],
      );
      const grant = ReleaseGrant(_cap, '/home');
      GrantInspection inspect() => provisioner.holdsCapability(
        capabilitySid: _cap,
        path: '/home',
        inheritance: any(named: 'inheritance'),
      );
      when(inspect).thenReturn(const GrantInspectionFailed('unreadable'));
      for (final request in [shared, grant]) {
        expect(await handler().call(request), isA<ProvisionFailedResponse>());
      }
      verifyNever(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: '/home'),
      );
      when(inspect).thenReturn(const GrantHeld());
      when(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: '/home'),
      ).thenReturn('denied');
      expect(await handler().call(shared), isA<ProvisionFailedResponse>());
      when(
        () => provisioner.revoke(containerSid: _sid, path: '/ws'),
      ).thenReturn('denied');
      expect(
        await handler().call(
          const ReverseWorkspace(
            profileName: 'app',
            workspaceRoot: '/ws',
            widenedRoots: [],
          ),
        ),
        isA<ProvisionFailedResponse>(),
      );
      verifyNever(() => provisioner.dispose(_sid));
    });

    test(
      'a deleted object does not prevent cleanup of other owned entries',
      () async {
        final worker = WindowsProvisionCommandHandler(
          provisioner: provisioner,
          fileSystem: fs,
          identity: (path) => path == '/gone' ? null : 'id',
        );
        final held = <String>{'/opt/bin'};
        when(
          () => provisioner.holdsCapability(
            capabilitySid: _cap,
            path: any(named: 'path'),
            rights: any(named: 'rights'),
            inheritance: any(named: 'inheritance'),
            exact: true,
          ),
        ).thenAnswer(
          (call) => held.contains(call.namedArguments[#path])
              ? const GrantHeld()
              : const GrantMissing(),
        );
        when(
          () => provisioner.grantCapability(
            capabilitySid: _cap,
            path: any(named: 'path'),
            rights: any(named: 'rights'),
            inheritance: any(named: 'inheritance'),
          ),
        ).thenAnswer((call) {
          held.add(call.namedArguments[#path] as String);
          return null;
        });
        when(
          () => provisioner.revokeCapability(
            capabilitySid: _cap,
            path: any(named: 'path'),
          ),
        ).thenAnswer((call) {
          held.remove(call.namedArguments[#path]);
          return null;
        });
        final proposal =
            await worker.call(
                  const GrantSharedRead(
                    capabilitySid: _cap,
                    readRoots: ['/home', '/opt/bin'],
                    holes: ['/home/.ssh'],
                    inspect: true,
                  ),
                )
                as SharedReadApplied;
        expect(proposal.entries.map((e) => e.owned), [true, false]);
        expect(proposal.entries.map((e) => e.recursive), [false, true]);
        expect(held, {'/opt/bin'});
        expect(
          await worker.call(
            ChangeShared(_cap, proposal.entries, remove: false),
          ),
          isA<SharedReadApplied>(),
        );
        expect(held, {'/home', '/opt/bin'});
        final removal = ChangeShared(_cap, [
          const SharedPermission('/gone', 'id', recursive: false, owned: true),
          ...proposal.entries,
        ], remove: true);
        expect(await worker.call(removal), isA<SharedReadApplied>());
        expect(await worker.call(removal), isA<SharedReadApplied>());
        expect(held, {'/opt/bin'});
      },
    );

    test(
      'cleanup leaves pre-existing access intact and refuses substitutions',
      () async {
        final worker = WindowsProvisionCommandHandler(
          provisioner: provisioner,
          fileSystem: fs,
          identity: (_) => 'new',
        );
        const existing = SharedPermission(
          '/home',
          'old',
          recursive: false,
          owned: false,
        );
        const replaced = SharedPermission(
          '/home/notes',
          'old',
          recursive: false,
          owned: true,
        );
        expect(
          await worker.call(const ChangeShared(_cap, [existing], remove: true)),
          isA<SharedReadApplied>(),
        );
        expect(
          await worker.call(const ChangeShared(_cap, [replaced], remove: true)),
          isA<ProvisionFailedResponse>(),
        );
        verifyNever(
          () => provisioner.revokeCapability(
            capabilitySid: _cap,
            path: any(named: 'path'),
          ),
        );
      },
    );

    test('grants each root to the capability and returns applied', () async {
      final response = await handler().call(
        grant(readRoots: const ['/home', '/opt/bin']),
      );

      expect(response, isA<SharedReadApplied>());
      verify(
        () => provisioner.grantCapability(capabilitySid: _cap, path: '/home'),
      ).called(1);
      verify(
        () =>
            provisioner.grantCapability(capabilitySid: _cap, path: '/opt/bin'),
      ).called(1);
    });

    test(
      'protects present and future secrets without replacing ACLs',
      () async {
        fs.directory('/home/.ssh').createSync();
        fs.directory('/home/.config').createSync();
        fs.directory('/home/projects').createSync();
        fs.file('/home/.config/visible').createSync();
        await handler().call(
          grant(holes: const ['/home/.ssh', '/home/.config/gh']),
        );
        for (final path in [
          '/home',
          '/home/.config',
          '/home/.config/visible',
        ]) {
          verify(
            () => provisioner.grantCapability(
              capabilitySid: _cap,
              path: path,
              inheritance: NO_INHERITANCE,
            ),
          ).called(1);
        }
        verify(
          () => provisioner.grantCapability(
            capabilitySid: _cap,
            path: '/home/projects',
          ),
        ).called(1);
        verifyNever(
          () => provisioner.grantCapability(
            capabilitySid: _cap,
            path: '/home/.ssh',
            inheritance: any(named: 'inheritance'),
          ),
        );
      },
    );

    test('a capability grant failure reverses what was granted', () async {
      when(
        () => provisioner.grantCapability(
          capabilitySid: any(named: 'capabilitySid'),
          path: '/opt/bin',
        ),
      ).thenReturn('access denied');

      final response = await handler().call(
        grant(readRoots: const ['/home', '/opt/bin']),
      );

      expect(response, isA<ProvisionFailedResponse>());
      verify(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: '/home'),
      ).called(1);
    });

    test('reverse skips a root that never held the capability', () async {
      when(
        () => provisioner.holdsCapability(
          capabilitySid: any(named: 'capabilitySid'),
          path: '/never',
          inheritance: any(named: 'inheritance'),
        ),
      ).thenReturn(const GrantMissing());

      await handler().call(
        const ReverseSharedRead(
          capabilitySid: _cap,
          readRoots: ['/home', '/never'],
          holes: [],
        ),
      );

      verify(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: '/home'),
      ).called(1);
      verifyNever(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: '/never'),
      );
    });

    test('reverse never modifies a protected object', () async {
      final response = await handler().call(
        const ReverseSharedRead(
          capabilitySid: _cap,
          readRoots: ['/home'],
          holes: ['/home/.ssh'],
        ),
      );

      expect(response, isA<Reversed>());
      verifyNever(
        () => provisioner.revokeCapability(
          capabilitySid: _cap,
          path: '/home/.ssh',
        ),
      );
      verify(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: '/home'),
      ).called(1);
    });
  });

  group('ancestors', () {
    void holding(Map<String, GrantInspection> byPath) {
      for (final entry in byPath.entries) {
        when(
          () => provisioner.holdsCapability(
            capabilitySid: any(named: 'capabilitySid'),
            path: entry.key,
            exact: true,
            rights: fileReadAttributes,
            inheritance: any(named: 'inheritance'),
          ),
        ).thenReturn(entry.value);
      }
    }

    const inspect = InspectAncestors(
      capabilitySid: _cap,
      paths: [r'C:\', r'C:\Users'],
    );
    const grant = GrantAncestors(
      capabilitySid: _cap,
      paths: [r'C:\', r'C:\Users'],
      executable: r'C:\bestie.exe',
      leadingArguments: ['run', r'C:\bestie.dart'],
    );

    test('inspect reports the paths not held this-folder-only', () async {
      holding({
        r'C:\': const GrantHeld(),
        r'C:\Users': const GrantMissing(),
      });

      final response = await handler().call(inspect);

      expect(
        response,
        isA<AncestorsInspected>().having(
          (r) => r.missing,
          'missing',
          [r'C:\Users'],
        ),
      );
      verify(
        () => provisioner.holdsCapability(
          capabilitySid: _cap,
          path: r'C:\',
          exact: true,
          rights: fileReadAttributes,
          inheritance: NO_INHERITANCE,
        ),
      ).called(1);
    });

    test('inspection fails for an unreadable DACL', () async {
      holding({
        r'C:\': const GrantInspectionFailed('unreadable'),
        r'C:\Users': const GrantHeld(),
      });

      final response = await handler().call(inspect);

      expect(response, isA<ProvisionFailedResponse>());
    });

    test(
      'grant runs the helper elevated and confirms from the DACLs',
      () async {
        holding({r'C:\': const GrantHeld(), r'C:\Users': const GrantHeld()});
        when(
          () => elevator.run(
            executable: any(named: 'executable'),
            arguments: any(named: 'arguments'),
          ),
        ).thenReturn(const ElevatedRunCompleted(0));

        final response = await handler().call(grant);

        expect(response, isA<AncestorGrantApplied>());
        verify(
          () => elevator.run(
            executable: r'C:\bestie.exe',
            arguments: [
              'run',
              r'C:\bestie.dart',
              grantSandboxAncestorsFlag,
              'add',
              r'C:\',
              '',
              r'C:\Users',
              '',
            ],
          ),
        ).called(1);
      },
    );

    test('reset reports only the folders that still have access', () async {
      const reset = GrantAncestors(
        capabilitySid: _cap,
        paths: [r'C:\', r'C:\Users'],
        executable: r'C:\bestie.exe',
        identities: {r'C:\': 'root', r'C:\Users': 'users'},
        remove: true,
      );
      when(
        () => elevator.run(
          executable: reset.executable,
          arguments: [
            grantSandboxAncestorsFlag,
            'remove',
            r'C:\',
            'root',
            r'C:\Users',
            'users',
          ],
        ),
      ).thenReturn(const ElevatedRunCompleted(2));
      holding({r'C:\': const GrantHeld(), r'C:\Users': const GrantMissing()});

      final response = await handler().call(reset);

      expect(
        response,
        isA<ProvisionFailedResponse>()
            .having((r) => r.operation, 'operation', 'remove ancestors')
            .having((r) => r.reason, 'reason', endsWith(r'on C:\')),
      );

      holding({r'C:\': const GrantMissing()});
      expect(await handler().call(reset), isA<AncestorGrantApplied>());
    });

    test('grant is refused when the user declines the prompt', () async {
      when(
        () => elevator.run(
          executable: any(named: 'executable'),
          arguments: any(named: 'arguments'),
        ),
      ).thenReturn(const ElevatedRunDeclined());

      final response = await handler().call(grant);

      expect(response, isA<AncestorGrantRefused>());
      verifyNever(
        () => provisioner.holdsCapability(
          capabilitySid: any(named: 'capabilitySid'),
          path: any(named: 'path'),
          exact: true,
          rights: fileReadAttributes,
          inheritance: any(named: 'inheritance'),
        ),
      );
    });

    test('grant fails when the helper cannot run', () async {
      when(
        () => elevator.run(
          executable: any(named: 'executable'),
          arguments: any(named: 'arguments'),
        ),
      ).thenReturn(const ElevatedRunFailed('no shell'));

      final response = await handler().call(grant);

      expect(
        response,
        isA<ProvisionFailedResponse>()
            .having((r) => r.operation, 'operation', 'elevate')
            .having((r) => r.reason, 'reason', 'no shell'),
      );
    });

    test('grant fails, naming the missing grants, when the DACLs say '
        'so after the helper', () async {
      holding({r'C:\': const GrantHeld(), r'C:\Users': const GrantMissing()});
      when(
        () => elevator.run(
          executable: any(named: 'executable'),
          arguments: any(named: 'arguments'),
        ),
      ).thenReturn(const ElevatedRunCompleted(2));

      final response = await handler().call(grant);

      expect(
        response,
        isA<ProvisionFailedResponse>()
            .having((r) => r.operation, 'operation', 'grant ancestors')
            .having((r) => r.reason, 'reason', contains(r'C:\Users'))
            .having((r) => r.reason, 'reason', contains('2')),
      );
    });
  });

  test('an unapplied journal entry leaves the ACL untouched', () async {
    when(
      () => provisioner.holdsCapability(
        capabilitySid: _cap,
        path: '/cache',
        inheritance: NO_INHERITANCE,
      ),
    ).thenReturn(const GrantMissing());
    expect(
      await handler().call(const ReleaseGrant(_cap, '/cache')),
      isA<Reversed>(),
    );
    verifyNever(
      () => provisioner.revokeCapability(capabilitySid: _cap, path: '/cache'),
    );
  });

  test('an unverified grant rolls back', () async {
    when(() => provisioner.holds(any())).thenReturn(const GrantMissing());
    expect(await apply(handler(), plan()), isA<ProvisionFailedResponse>());
    verify(
      () => provisioner.revokeCapability(capabilitySid: _cap, path: '/ws'),
    ).called(1);
  });

  test('failed cleanup stays visible', () async {
    when(() => provisioner.removeLoopback(_sid)).thenReturn('denied');
    expect(
      await handler().call(const ReleaseProfile('session')),
      isA<ProvisionFailedResponse>(),
    );
    verifyNever(() => provisioner.dispose(any()));
    when(
      () => provisioner.revokeCapability(capabilitySid: _cap, path: '/cache'),
    ).thenReturn('denied');
    expect(
      await handler().call(const ReleaseGrant(_cap, '/cache')),
      isA<ProvisionFailedResponse>(),
    );
  });

  group('reverse workspace', () {
    test(
      'derives, revokes the write grants, and deletes the profile',
      () async {
        final response = await handler().call(
          const ReverseWorkspace(
            profileName: 'bestie.sandbox.test',
            workspaceRoot: '/ws',
            widenedRoots: ['/home/.pub-cache'],
          ),
        );

        expect(response, isA<Reversed>());
        verify(() => provisioner.provision('bestie.sandbox.test')).called(1);
        verify(
          () => provisioner.revoke(containerSid: _sid, path: '/ws'),
        ).called(1);
        verify(
          () =>
              provisioner.revoke(containerSid: _sid, path: '/home/.pub-cache'),
        ).called(1);
        verify(() => provisioner.removeLoopback(_sid)).called(1);
        verify(() => provisioner.dispose(_sid)).called(1);
      },
    );

    test('a profile that cannot be derived fails reversal', () async {
      when(
        () => provisioner.provision(any()),
      ).thenReturn(const ProvisionFailed('gone'));

      final response = await handler().call(
        const ReverseWorkspace(
          profileName: 'bestie.sandbox.gone',
          workspaceRoot: '/ws',
          widenedRoots: [],
        ),
      );

      expect(response, isA<ProvisionFailedResponse>());
      verifyNever(() => provisioner.dispose(any()));
    });
  });
}
