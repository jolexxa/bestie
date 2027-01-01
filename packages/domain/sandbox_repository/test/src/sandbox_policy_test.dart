import 'dart:async';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:mocktail/mocktail.dart';
import 'package:process_host/process_host.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';

class _Targets extends Mock implements SandboxTargets {}

class _Backend extends Mock implements SandboxBackend {}

class _Box extends Fake implements Sandbox {}

SandboxPolicy _settings({
  List<String> saved = const [],
  List<ReadGrant> reads = const [],
  String workspace = '/ws',
  GrantScope scope = GrantScope.persistent,
  NetworkTier network = NetworkTier.all,
}) => SandboxPolicy(
  platform: LinuxPlatform(
    architecture: OSArchitecture.linuxX64,
    homeDir: '/home/me',
    tempDir: '/tmp',
    workingDirectory: workspace,
    bestieDir: '/home/me/.bestie',
    configFile: '/home/me/.bestie/bestie.json',
    conversationsDir: '',
    curlLibraryPath: '',
    caCertPath: '',
    creditsPath: '',
    serverExecutable: const ProgramCommand(executable: ''),
  ),
  model: SandboxPlatformModel.linux,
  workspace: workspace,
  scope: scope,
  programRoots: const ['/opt'],
  saved: saved,
  reads: reads,
  network: network,
);

AccessTarget _target(String path) => AccessTarget(path, path, path, 'identity');

void main() {
  late _Backend backend;
  late _Targets targets;
  late SandboxRepository repository;
  late List<SandboxSpec> specs;
  late Map<String, TargetLookup> paths;
  late Future<SandboxAcquisition> Function(SandboxSpec) provision;
  SandboxAcquired success(SandboxSpec spec) => SandboxAcquired(
    _Box(),
    SandboxEnforcement(
      enforced: const {
        SandboxCapability.filesystemWrite,
        SandboxCapability.filesystemRead,
      },
      readableFiles: spec.fileGrants.keys.toList(),
      readableRoots: [...spec.readableRoots, ...spec.directoryGrants.keys],
      writableRoots: spec.writableRoots,
      network: NetworkConfined(spec.network),
      backend: 'test',
    ),
  );
  setUpAll(() {
    registerFallbackValue(const SandboxSpec(workspaceRoot: '/ws'));
    registerFallbackValue(_Box());
    registerFallbackValue(_target('/x'));
  });
  setUp(() {
    specs = [];
    paths = {};
    backend = _Backend();
    targets = _Targets();
    when(() => targets.resolve(any())).thenAnswer((call) {
      final path = call.positionalArguments.single as String;
      return paths[path] ?? _target(path);
    });
    when(() => targets.directory(any())).thenReturn(true);
    when(
      () => targets.approve(any()),
    ).thenAnswer((call) => call.positionalArguments.single as AccessTarget);
    provision = (spec) async => success(spec);
    when(() => backend.acquire(any())).thenAnswer((call) {
      final spec = call.positionalArguments.single as SandboxSpec;
      specs.add(spec);
      return provision(spec);
    });
    when(() => backend.release(any())).thenAnswer((_) async {});
    when(backend.dispose).thenAnswer((_) async {});
    repository = SandboxRepository(backend, targets: targets);
    addTearDown(repository.dispose);
  });

  Future<void> start([SandboxPolicy? policy]) async {
    repository.configure(policy ?? _settings());
    expect(await repository.confine(), isA<Confined>());
  }

  NeedsConsent ask(String path) => repository.evaluate(path) as NeedsConsent;
  Future<PolicyChange> grant(
    NeedsConsent request, {
    PolicyChange Function(String)? persist,
  }) async {
    final candidate = await repository.prepareGrant(request);
    if (candidate is PolicyChange) return candidate;
    candidate as GrantCandidate;
    final result =
        repository.validateGrant(candidate) ??
        persist?.call(candidate.target.path) ??
        const PolicyApplied();
    return repository.finishGrant(candidate, result);
  }

  test(
    'command contexts do not survive a policy round trip or directory swap',
    () async {
      expect(repository.commandContext('/ws'), isNull);
      await start();
      final original = repository.commandContext('/ws')!;
      expect(repository.commandContext('/elsewhere'), isNull);
      expect(original.matches(repository.commandContext('/ws')), isTrue);
      paths['/ws'] = const AccessTarget('/ws', '/ws', '/ws', 'changed');
      expect(repository.commandContext('/ws'), isNull);
      paths.clear();
      repository.configure(null);
      await start();
      expect(original.matches(repository.commandContext('/ws')), isFalse);
    },
  );

  test('read grants distinguish a file from a tree at the same path', () {
    const file = ReadGrant('/item', TargetKind.file);
    final grants = {
      file,
      ReadGrant(file.path, file.kind),
      const ReadGrant('/item', TargetKind.directory),
    };
    expect(grants, hasLength(2));
  });

  test('unexpected errors while approving block future launches', () async {
    await start();
    expect(await repository.canAddParentAccess(), isFalse);
    final request = ask('/extra');
    when(
      () => targets.approve(request.target),
    ).thenThrow(StateError('identity lost'));
    expect(await grant(request), isA<PolicyRejected>());
    expect(await repository.confine(), isA<ConfinementRefused>());
  });

  test('reset cannot proceed with an unverifiable workspace', () async {
    await start();
    paths['/ws'] = const TargetUnavailable('gone');
    expect(await repository.reset(), isA<PolicyRejected>());
    expect(await repository.confine(), isA<ConfinementRefused>());
  });

  test(
    'a workspace replaced during dispatch invalidates the command',
    () async {
      await start();
      final decision = repository.confine();
      paths['/ws'] = const TargetUnavailable('gone');
      expect(await decision, isA<ConfinementRefused>());
    },
  );

  group('read policy', () {
    AccessTarget file(String identity) => AccessTarget(
      '/one',
      '/one',
      '/one',
      identity,
      kind: TargetKind.file,
    );
    AccessEvaluation read(String path) =>
        repository.evaluate(path, mode: AccessMode.read);
    setUp(() {
      paths['/one'] = file('original');
      when(() => targets.directory('/one')).thenReturn(false);
    });
    test(
      'checks protected and missing paths before existing coverage',
      () async {
        await start();
        paths['/ws/missing'] = const AccessTarget(
          '/ws/missing',
          '/ws/missing',
          '/ws',
          'id',
        );
        expect(read('/ws/missing'), isA<AccessDenied>());
        expect(read('~/.ssh/id'), isA<AccessDenied>());
        expect(read('/usr/local'), isA<AlreadyAllowed>());
        expect(read('/ws/src'), isA<AlreadyAllowed>());
        expect(repository.evaluate('/one'), isA<AccessDenied>());
      },
    );
    test('a pending approval is bound to the original file', () async {
      await start();
      final approval = read('/one') as NeedsConsent;
      paths['/one'] = file('replacement');
      expect(await grant(approval), isA<PolicyRejected>());
      verifyNever(() => targets.approve(any()));
    });
    test(
      'follows safe saves but drops type changes without widening',
      () async {
        await start(_settings(scope: GrantScope.session));
        expect(await grant(read('/one') as NeedsConsent), isA<PolicyApplied>());
        expect(read('/one'), isA<AlreadyAllowed>());
        expect(read('/sibling'), isA<NeedsConsent>());
        paths['/one'] = file('new');
        expect(await repository.confine(), isA<Confined>());
        expect(specs.last.fileGrants, {'/one': 'new'});
        expect(specs.last.writableRoots, isNot(contains('/one')));
        paths['/one'] = _target('/one');
        expect(await repository.confine(), isA<Confined>());
        expect(specs.last.fileGrants, isEmpty);
        expect(specs.last.directoryGrants, isEmpty);
      },
    );
    test(
      'reload skips an alias, a protected path and a mismatched kind',
      () async {
        paths['/alias'] = const AccessTarget(
          '/alias',
          '/other',
          '/other',
          'id',
        );
        await start(
          _settings(
            reads: const [
              ReadGrant('/one', TargetKind.directory),
              ReadGrant('/alias', TargetKind.directory),
              ReadGrant('/home/me/.ssh', TargetKind.directory),
              ReadGrant('/outside', TargetKind.directory),
            ],
          ),
        );
        expect(specs.single.directoryGrants.keys, ['/outside']);
        expect(specs.single.fileGrants, isEmpty);
        expect(read('/outside/child'), isA<AlreadyAllowed>());
        expect(repository.evaluate('/outside'), isA<NeedsConsent>());
      },
    );
    test('forgetting writes preserves a separately granted read', () async {
      await start(_settings(scope: GrantScope.session));
      expect(await grant(read('/other') as NeedsConsent), isA<PolicyApplied>());
      expect(await grant(ask('/other')), isA<PolicyApplied>());
      expect(await repository.forget(), isA<PolicyApplied>());
      expect(read('/other'), isA<AlreadyAllowed>());
      expect(repository.evaluate('/other'), isA<NeedsConsent>());
      expect(
        await repository.forget(mode: AccessMode.read),
        isA<PolicyApplied>(),
      );
      expect(read('/other'), isA<NeedsConsent>());
    });
  });

  test('protects secrets, aliases, ancestors and reserved mounts', () async {
    paths['/alias'] = const AccessTarget(
      '/alias',
      '/home/me/.ssh',
      '/home/me/.ssh',
      'id',
    );
    paths['/var/run'] = const AccessTarget('/var/run', '/run', '/run', 'id');
    await start();
    for (final path in [
      '/',
      '~',
      '~/.ssh/key',
      '~/.config',
      '/alias',
      '/var/run',
      '/sys',
      '/proc',
      '/dev/shm',
    ]) {
      expect(repository.evaluate(path), isA<AccessDenied>(), reason: path);
    }
    expect(repository.evaluate('/ws/out'), isA<AlreadyAllowed>());
    expect(ask('~/.cargo').shownPath, '~/.cargo');
    expect(ask('~/safe').target.path, '/home/me/safe');
  });

  test(
    'skips unsafe settings, refuses an unsafe workspace',
    () async {
      paths['/gone'] = const AccessTarget('/gone', '/gone', '/', 'id');
      await start(_settings(saved: ['/gone', '/proc', '/ok']));
      expect(specs.single.writableRoots, contains('/ok'));
      expect(specs.single.writableRoots, isNot(contains('/gone')));
      expect(
        (repository.readiness.value as SandboxReady).notice,
        contains('/proc'),
      );
      repository.configure(_settings(workspace: '/home/me'));
      expect(await repository.confine(), isA<ConfinementRefused>());
      expect(specs, hasLength(1));
    },
  );

  test('changed identity invalidates consent and active grants', () async {
    await start();
    final request = ask('/cache');
    paths['/cache'] = const AccessTarget('/cache', '/cache', '/cache', 'new');
    expect(await grant(request), isA<PolicyRejected>());
    verifyNever(() => targets.approve(any()));
    await start(_settings(saved: ['/cache']));
    paths.remove('/cache');
    expect(await repository.confine(), isA<ConfinementRefused>());
  });

  test(
    'creates the requested folder only after approval and publishes once',
    () async {
      paths['/cache/new'] = const AccessTarget(
        '/cache/new',
        '/cache/new',
        '/cache',
        'id',
      );
      await start();
      final request = ask('/cache/new');
      expect(request.target.needsCreation, isTrue);
      verifyNever(() => targets.approve(any()));
      when(() => targets.approve(request.target)).thenAnswer((_) {
        paths.remove('/cache/new');
        return _target('/cache/new');
      });
      final outcome = await grant(
        request,
        persist: (path) {
          expect(specs, hasLength(2));
          expect(
            (repository.plan as SandboxPlanned).spec.writableRoots,
            isNot(contains(path)),
          );
          repository.configure(_settings(saved: [path]));
          return const PolicyApplied();
        },
      );
      expect(outcome, isA<PolicyApplied>());
      expect(await repository.confine(), isA<Confined>());
      expect(specs, hasLength(2));
      expect(specs.last.writableRoots, contains('/cache/new'));
      expect(specs.last.writableRoots, isNot(contains('/cache')));
    },
  );

  test(
    'failed grants require fresh consent and restore verified access',
    () async {
      await start();
      provision = (spec) async => spec.writableRoots.contains('/cache')
          ? const SandboxUnavailable('failed')
          : success(spec);
      expect(await grant(ask('/cache')), isA<PolicyRejected>());
      expect(repository.evaluate('/cache'), isA<NeedsConsent>());
      expect(await repository.confine(), isA<Confined>());
      expect(specs.last, specs.first);
    },
  );

  test('a failed save rolls back before dispatch', () async {
    await start();
    final pending = grant(
      ask('/cache'),
      persist: (_) => const PolicyRejected('read only'),
    );
    final launch = repository.confine();
    expect(await pending, isA<PolicyRejected>());
    expect(await launch, isA<Confined>());
    expect(specs, hasLength(3));
    expect(specs.last, specs.first);
  });

  test(
    'rollback uncertainty blocks dispatch',
    () async {
      await start();
      provision = (spec) async => const SandboxUnavailable('failed');
      expect(await grant(ask('/cache')), isA<PolicyRejected>());
      expect(await repository.confine(), isA<ConfinementRefused>());
    },
  );

  test('session grants survive toggles and disappear on forget', () async {
    await start(_settings(scope: GrantScope.session, saved: ['/old']));
    final first = grant(ask('/one'));
    final second = grant(ask('/two'));
    expect(await first, isA<PolicyApplied>());
    expect(await second, isA<PolicyApplied>());
    repository.configure(null);
    expect(await repository.confine(), isA<Unconfined>());
    await start(
      _settings(scope: GrantScope.session, network: NetworkTier.none),
    );
    expect(specs.last.writableRoots, containsAll(['/one', '/two']));
    expect(specs.last.writableRoots, isNot(contains('/old')));
    expect(await repository.forget(), isA<PolicyApplied>());
    expect(specs.last.writableRoots, isNot(contains('/one')));
  });

  test(
    'a failed narrowing never falls back to stale or unconfined access',
    () async {
      await start(_settings(saved: ['/cache']));
      provision = (spec) async => const SandboxUnavailable('failed');
      repository.configure(_settings());
      expect(await repository.forget(), isA<PolicyRejected>());
      expect(await repository.confine(), isA<ConfinementRefused>());
    },
  );

  test('a newer config supersedes an in-flight candidate', () async {
    await start();
    final gate = Completer<void>();
    provision = (spec) async {
      await gate.future;
      return success(spec);
    };
    final pending = grant(ask('/cache'));
    await pumpEventQueue();
    repository.configure(_settings(network: NetworkTier.none));
    final launch = repository.confine();
    gate.complete();
    expect(await pending, isA<PolicyRejected>());
    expect(await launch, isA<Confined>());
    expect(specs.last.network, NetworkTier.none);
    expect(specs.last.writableRoots, isNot(contains('/cache')));
  });

  test(
    'an inaccessible protected path blocks even an unrelated launch',
    () async {
      paths['/home/me/.ssh'] = const TargetUnavailable('permission denied');
      repository.configure(_settings());
      expect(await repository.confine(), isA<ConfinementRefused>());
      expect(repository.evaluate('/ws/out'), isA<AccessDenied>());
      expect(specs, isEmpty);
    },
  );

  test('missing workspaces cannot silently fall back', () async {
    paths['/ws'] = const TargetUnavailable('gone');
    repository.configure(_settings());
    expect(await repository.confine(), isA<ConfinementRefused>());
    expect(specs, isEmpty);
  });

  test('refuses files and expands relative paths at the workspace', () async {
    await start();
    when(() => targets.directory('/file')).thenReturn(false);
    expect(repository.evaluate('/file'), isA<AccessDenied>());
    expect(repository.evaluate('relative'), isA<AlreadyAllowed>());
    paths['/home/me/.ssh'] = const AccessTarget(
      '/home/me/.ssh',
      '/ws',
      '/ws',
      'alternate',
    );
    expect(await repository.confine(), isA<ConfinementRefused>());
  });

  test('cancellation after the host starts never persists approval', () async {
    await start();
    final candidate =
        await repository.prepareGrant(ask('/cache')) as GrantCandidate;
    expect(repository.commandContext('/ws'), isNull);
    expect(repository.evaluate('/cache'), isA<NeedsConsent>());
    final launch = repository.confine();
    final result = await repository.finishGrant(
      candidate,
      const PolicyRejected('withdrawn'),
    );
    expect(await launch, isA<Confined>());
    expect(repository.validateGrant(candidate), isA<PolicyRejected>());
    expect(
      await repository.finishGrant(candidate, const PolicyApplied()),
      isA<PolicyRejected>(),
    );
    expect(result, isA<PolicyRejected>());
    expect(specs.last, specs.first);
  });

  test('rechecks identity after releasing the old confinement', () async {
    await start();
    when(() => backend.release(any())).thenAnswer((_) async {
      paths['/cache'] = const AccessTarget(
        '/cache',
        '/cache',
        '/cache',
        'replacement',
      );
    });
    expect(await grant(ask('/cache')), isA<PolicyRejected>());
    expect(specs, [specs.first, specs.first]);
    expect(await repository.confine(), isA<Confined>());
  });

  test(
    'reporting a writable path without enforcement is insufficient',
    () async {
      await start();
      provision = (spec) async => spec.writableRoots.contains('/cache')
          ? SandboxAcquired(
              _Box(),
              success(spec).enforcement.copyWith(enforced: {}),
            )
          : success(spec);
      expect(await grant(ask('/cache')), isA<PolicyRejected>());
      expect(specs.last, specs.first);
    },
  );

  test('a failed creation cannot change the active policy', () async {
    paths['/new'] = const AccessTarget('/new', '/new', '/', 'parent');
    await start();
    when(
      () => targets.approve(any()),
    ).thenReturn(const TargetUnavailable('read only'));
    expect(await grant(ask('/new')), isA<PolicyRejected>());
    expect(specs, hasLength(1));
    expect(ask('/new').target.needsCreation, isTrue);
  });

  test('a host exception cannot allow writes under a failed policy', () async {
    repository.configure(_settings());
    expect(repository.evaluate('/ws'), isA<AccessDenied>());
    expect(await repository.confine(), isA<Confined>());
    final pending = ask('/cache');
    provision = (spec) async => throw StateError('host unavailable');
    repository.configure(_settings(network: NetworkTier.none));
    expect(await repository.confine(), isA<ConfinementRefused>());
    expect(repository.evaluate('/ws'), isA<AccessDenied>());
    expect(repository.evaluate('/cache'), isA<AccessDenied>());
    expect(await grant(pending), isA<PolicyRejected>());
    verifyNever(() => targets.approve(any()));
  });

  test('a replacement invalidates a session grant on reload', () async {
    final policy = _settings(scope: GrantScope.session);
    await start(policy);
    expect(await grant(ask('/cache')), isA<PolicyApplied>());
    paths['/cache'] = const AccessTarget(
      '/cache',
      '/cache',
      '/cache',
      'replacement',
    );
    await start(policy);
    expect(specs.last.writableRoots, isNot(contains('/cache')));
    expect(
      (repository.readiness.value as SandboxReady).notice,
      contains('/cache'),
    );
  });

  test(
    'an uncertain save blocks launches until policy reconciliation',
    () async {
      await start();
      final result = await grant(
        ask('/cache'),
        persist: (_) => const PublicationUnknown('disk failure'),
      );
      expect(result, isA<PublicationUnknown>());
      expect(repository.status.current, isA<SandboxInitializationFailed>());
      expect(specs.last, specs.first);
      expect(await repository.confine(), isA<ConfinementRefused>());
      expect(repository.evaluate('/cache'), isA<AccessDenied>());
      await start(_settings(saved: ['/cache']));
      expect(repository.evaluate('/cache'), isA<AlreadyAllowed>());
    },
  );

  test(
    'a missing policy notification blocks even a reported success',
    () async {
      await start();
      final result = await grant(ask('/cache'));
      expect(result, isA<PublicationUnknown>());
      expect(await repository.confine(), isA<ConfinementRefused>());
    },
  );

  test(
    'a denial follows canonical path and mode until explicitly forgotten',
    () async {
      await start();
      final write = ask('/cache');
      repository.decline(write.mode, write.target.path);
      paths['/alias'] = const AccessTarget(
        '/alias',
        '/cache',
        '/cache',
        'identity',
      );
      final denied = repository.evaluate('/alias') as AccessDenied;
      expect(denied.reason, 'denied by sandbox policy');
      expect(
        repository.evaluate('/cache', mode: AccessMode.read),
        isA<NeedsConsent>(),
      );
      expect(await grant(write), isA<PolicyRejected>());
      await repository.forget(mode: AccessMode.read);
      expect(repository.evaluate('/cache'), isA<AccessDenied>());
      await repository.forget();
      expect(repository.evaluate('/cache'), isA<NeedsConsent>());
    },
  );

  test('a superseded target cannot be published after warmup', () async {
    await start();
    final candidate =
        await repository.prepareGrant(ask('/cache')) as GrantCandidate;
    paths['/cache'] = const AccessTarget(
      '/cache',
      '/cache',
      '/cache',
      'replacement',
    );
    final refusal = repository.validateGrant(candidate);
    expect(refusal, isA<PolicyRejected>());
    await repository.finishGrant(candidate, refusal!);
    expect(specs.last, specs.first);
  });

  test('a session publication failure blocks access until verified', () async {
    await start(_settings(scope: GrantScope.session));
    final candidate =
        await repository.prepareGrant(ask('/cache')) as GrantCandidate;
    expect(repository.validateGrant(candidate), isNull);
    when(() => targets.resolve('/cache')).thenThrow(StateError('unavailable'));
    expect(
      await repository.finishGrant(candidate, const PolicyApplied()),
      isA<PublicationUnknown>(),
    );
    expect(repository.commandContext('/ws'), isNull);
  });

  test('a host omitting the requested root cannot authorize it', () async {
    await start();
    provision = (_) async => success(specs.first);
    expect(await grant(ask('/cache')), isA<PolicyRejected>());
    expect(specs.last, specs.first);
  });

  test('disabling during approval invalidates the pending operation', () async {
    await start();
    final gate = Completer<void>();
    provision = (spec) async {
      await gate.future;
      return success(spec);
    };
    final pending = grant(ask('/cache'));
    await pumpEventQueue();
    repository.configure(null);
    gate.complete();
    expect(await pending, isA<PolicyRejected>());
    expect(await repository.confine(), isA<Unconfined>());
    expect(repository.evaluate('/cache'), isA<AlreadyAllowed>());
    expect(await repository.forget(), isA<PolicyRejected>());
  });

  test('reset revalidates the saved directories before rebuilding', () async {
    await start(_settings(saved: ['/old']));
    paths['/old'] = const TargetUnavailable('missing');
    await repository.reset();
    expect(specs.last.writableRoots, isNot(contains('/old')));
    expect(await repository.confine(), isA<Confined>());
  });

  test('a closed repository refuses further dispatch', () async {
    await start();
    final status = repository.status;
    expect(status.current, isA<SandboxReady>());
    expect(await repository.dispose(), isA<PolicyApplied>());
    expect(status.current, isNull);
    expect(await repository.confine(), isA<ConfinementRefused>());
  });
}
