import 'dart:async';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:config_repository/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _Dispatch extends Mock implements ToolDispatch {}

class _MockSandboxRepository extends Mock implements SandboxRepository {}

const _grantsKey = 'app.sandbox_write_grants';

extension on Command {
  CommandFlow get flow => body as CommandFlow;
}

void main() {
  final permit = _Dispatch();
  when(() => permit.current).thenReturn(true);
  when(() => permit.resumed).thenAnswer((_) async {});
  setUpAll(() {
    registerFallbackValue(const SandboxSpec(workspaceRoot: '/'));
    registerFallbackValue(const SandboxOff());
    registerFallbackValue(AccessMode.read);
    registerFallbackValue(
      const NeedsConsent(AccessTarget('/a', '/a', '/a', 'id'), '/a'),
    );
    registerFallbackValue(
      GrantCandidate(
        const SandboxSpec(workspaceRoot: '/'),
        const AccessTarget('/a', '/a', '/a', 'id'),
        AccessMode.write,
      ),
    );
    registerFallbackValue(const PolicyApplied());
  });

  late _MockSandboxRepository sandboxes;
  late FakeConfigRepository config;
  late BehaviorSubject<SandboxReadiness> readiness;
  late SandboxReadiness enabledState;

  setUp(() {
    sandboxes = _MockSandboxRepository();
    config = FakeConfigRepository();
    readiness = _seeded<SandboxReadiness>(const SandboxDisabled());
    enabledState = const SandboxReady();
    SandboxPlan active = const SandboxOff();
    when(() => sandboxes.plan).thenAnswer((_) => active);
    when(() => sandboxes.configure(any())).thenAnswer((call) {
      final policy = call.positionalArguments.single as SandboxPolicy?;
      readiness.add(policy == null ? const SandboxDisabled() : enabledState);
      return active = policy == null
          ? const SandboxOff()
          : SandboxPlanned(
              spec: policy.baseline.withWriteGrants(policy.saved),
            );
    });
    when(() => sandboxes.evaluate(any())).thenAnswer((
      call,
    ) {
      final raw = call.positionalArguments.single as String;
      final shown = raw == '../shared/cache'
          ? '/shared/cache'
          : raw.replaceFirst(RegExp(r'/$'), '');
      final path = shown.replaceFirst('~', '/home/cow');
      return NeedsConsent(AccessTarget(path, path, path, 'id'), shown);
    });
    when(
      () => sandboxes.forget(mode: any(named: 'mode')),
    ).thenAnswer((_) async => const PolicyApplied());
    when(() => sandboxes.prepareGrant(any())).thenAnswer((call) async {
      final ask = call.positionalArguments.single as NeedsConsent;
      return GrantCandidate(
        (active as SandboxPlanned).spec,
        ask.target,
        ask.mode,
      );
    });
    when(() => sandboxes.finishGrant(any(), any())).thenAnswer(
      (call) async => call.positionalArguments.last as PolicyChange,
    );
    when(() => sandboxes.readiness).thenAnswer((_) => readiness);
  });

  SandboxUseCase useCaseWith({
    GrantScope scope = GrantScope.persistent,
    bool enabled = true,
    NetworkTier networkTier = NetworkTier.all,
    SandboxPlatformModel sandboxModel = SandboxPlatformModel.posix,
    List<String> grants = const [],
  }) {
    config.setAll({
      'app.sandbox_agent_shell': enabled,
      'app.sandbox_network_tier': networkTier,
      _grantsKey: grants,
    });
    final approvals = ApprovalRepository();
    addTearDown(approvals.dispose);
    return SandboxUseCase(
      approvals: approvals,
      sandboxes: sandboxes,
      config: config,
      configKeys: SandboxConfigKeys.defaults(),
      sandboxModel: sandboxModel,
      grantScope: scope,
    );
  }

  SandboxPlan setup(SandboxUseCase useCase, {String? cwd}) =>
      useCase.setupSandbox(
        workingDirectory: cwd,
        platform: LinuxPlatform(
          architecture: OSArchitecture.linuxX64,
          homeDir: '/home/cow',
          tempDir: '/var/folders/cow/T',
          workingDirectory: '/work',
          bestieDir: '/home/cow/.bestie',
          configFile: '/home/cow/.bestie/bestie.json',
          conversationsDir: '/home/cow/.bestie/conversations',
          curlLibraryPath: '/opt/libcurl.so',
          caCertPath: '/opt/cacert.pem',
          creditsPath: '/opt/CREDITS.md',
          serverExecutable: const ProgramCommand(executable: '/opt/server'),
        ),
        programRoots: const ['/opt/bestie/bin', '/opt/bestie/editor'],
      );

  test('explicitly releases the startup gate when disabled', () {
    final plan = setup(useCaseWith(enabled: false));

    expect(plan, isA<SandboxOff>());
    verify(() => sandboxes.configure(null)).called(1);
  });

  test(
    'applies a config batch to the original workspace and drops revoked grants',
    () async {
      final useCase = useCaseWith(grants: const ['/old']);
      setup(useCase, cwd: '/project');
      clearInteractions(sandboxes);
      config
        ..announce({'unrelated'})
        ..setAll({
          'app.sandbox_network_tier': NetworkTier.none,
          _grantsKey: ['/new'],
        });
      final next = sandboxes.plan as SandboxPlanned;
      verify(() => sandboxes.configure(any())).called(1);
      expect(next.spec.network, NetworkTier.none);
      expect(next.spec.workspaceRoot, '/project');
      expect(next.spec.readableRoots, containsAll(['/opt/bestie/bin', '/new']));
      expect(next.spec.writableRoots, contains('/new'));
      expect(next.spec.writableRoots, isNot(contains('/old')));
      expect(next.spec.readableRoots, isNot(contains('/old')));
      expect(next.spec.deniedReads, contains('/home/cow/.ssh'));
      await useCase.dispose();
      config['app.sandbox_network_tier'] = NetworkTier.all;
      await pumpEventQueue();
      verifyNever(() => sandboxes.configure(any()));
    },
  );

  test('startup before setup needs no host decision', () async {
    final useCase = useCaseWith();
    expect(await useCase.startup, isA<SandboxDisabled>());
    await useCase.dispose();
  });

  test('startup does not wait for a disabled sandbox', () async {
    final useCase = useCaseWith(enabled: false);
    setup(useCase);
    expect(await useCase.startup, isA<SandboxDisabled>());
  });

  test('startup follows the adopted plan across live toggles', () async {
    enabledState = const SandboxAwaitingInitialization();
    final useCase = useCaseWith(enabled: false);
    setup(useCase);
    config['app.sandbox_agent_shell'] = true;
    expect(await useCase.startup, isA<SandboxAwaitingInitialization>());
    config['app.sandbox_agent_shell'] = false;
    expect(await useCase.startup, isA<SandboxDisabled>());
    config['app.sandbox_agent_shell'] = true;
    expect(await useCase.startup, isA<SandboxAwaitingInitialization>());
    verifyNever(sandboxes.initialize);
    await useCase.dispose();
  });

  test('startup waits for a decision without initiating setup', () async {
    enabledState = const SandboxPreparingHost();
    final useCase = useCaseWith();
    setup(useCase);
    final result = useCase.startup;
    readiness.add(const SandboxAwaitingInitialization());
    expect(await result, isA<SandboxAwaitingInitialization>());
    verifyNever(sandboxes.initialize);
  });

  test('a host-supplied workspace replaces the process directory', () {
    final plan = setup(useCaseWith(), cwd: '/project') as SandboxPlanned;
    expect(plan.spec.workspaceRoot, '/project');
    expect(plan.spec.writableRoots, contains('/project'));
    expect(plan.spec.writableRoots, isNot(contains('/work')));
  });

  test('adopts the planned spec at once', () {
    final useCase = useCaseWith();
    final plan = setup(useCase);

    expect(sandboxes.plan, same(plan));
    verify(() => sandboxes.configure(any())).called(1);
  });

  test('grants the saved directories for write, and so for read', () {
    final plan =
        setup(useCaseWith(grants: const ['/home/cow/.pub-cache']))
            as SandboxPlanned;

    expect(plan.spec.writableRoots, contains('/home/cow/.pub-cache'));
    expect(plan.spec.readableRoots, contains('/home/cow/.pub-cache'));
  });

  test('offers the write-access tool', () {
    expect(
      useCaseWith().definitions.definitionFor(requestWriteAccessName),
      isNotNull,
    );
  });

  group('requesting write access', () {
    ToolCallInvocation invocation(
      String path, {
      String tool = requestWriteAccessName,
      String reason = 'dart pub get keeps packages there',
      String agentId = 'primary',
    }) => ToolCallInvocation(
      identity: ToolCallIdentity(
        conversationId: 'c',
        agentId: agentId,
        responseId: 'r',
        callId: 'call-1',
      ),
      toolName: tool,
      outputPath: '/tmp/out',
      maxOutputChars: 4000,
      arguments: {'path': path, 'reason': reason},
    );

    /// Runs the ask, answers it as the user with [allow] once it shows, and
    /// hands back how the call settled.
    Future<JobOutcome> ask(
      SandboxUseCase useCase,
      String path, {
      required bool allow,
    }) async {
      final pending = useCase.respond(invocation(path), permit);
      await pumpEventQueue();
      final request = useCase.pendingApproval.value!;
      expect(request.reason, 'dart pub get keeps packages there');
      useCase.answerApproval(request.id, allow: allow);
      return (await pending).settled;
    }

    void onGrant(PolicyChange result) => when(
      () => sandboxes.prepareGrant(any()),
    ).thenAnswer((_) async => result);

    test(
      'a session grant carries the tool ID and leaves settings alone',
      () async {
        final useCase = useCaseWith(scope: GrantScope.session);
        setup(useCase);
        final policy =
            verify(() => sandboxes.configure(captureAny())).captured.single
                as SandboxPolicy;
        expect(policy.scope, GrantScope.session);
        final job = await useCase.respond(invocation('/shared'), permit);
        final request = useCase.pendingApproval.value!;
        expect(request.identity, invocation('/shared').identity);
        useCase.answerApproval(request.id, allow: true);
        expect(await job.settled, isA<JobSucceeded>());
        expect(config[_grantsKey], isEmpty);
        await useCase.dispose();
      },
    );

    test(
      'subagent file access persists kind without granting writes',
      () async {
        final useCase = useCaseWith();
        setup(useCase);
        const path = '/one';
        when(() => sandboxes.evaluate(path, mode: AccessMode.read)).thenReturn(
          const NeedsConsent(
            AccessTarget(path, path, path, 'id', kind: TargetKind.file),
            path,
            mode: AccessMode.read,
          ),
        );
        const previous = ReadGrant('/other', TargetKind.directory);
        config.set(useCase.configKeys.sandboxReadGrants.global, [previous]);
        final job = await useCase.respond(
          invocation(path, tool: requestReadAccessName, agentId: 'child'),
          permit,
        );
        final ask = useCase.pendingApproval.value! as FilesystemApproval;
        expect(ask.agentId, 'child');
        expect(ask.kind, TargetKind.file);
        expect(ask.create, isFalse);
        expect(ask.rights, contains('only the file'));
        useCase.answerApproval(ask.id, allow: true);
        expect(await job.settled, isA<JobSucceeded>());
        expect(config.resolve(useCase.configKeys.sandboxReadGrants.global), [
          previous,
          const ReadGrant(path, TargetKind.file),
        ]);
        expect(
          config.resolve(useCase.configKeys.sandboxWriteGrants.global),
          isEmpty,
        );
        await useCase.dispose();
      },
    );

    test('invalid access requests never reach the queue', () async {
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      for (final call in [
        invocation('/one', reason: ' '),
        invocation('/one', tool: 'unknown'),
      ]) {
        expect(
          await (await useCase.respond(call, permit)).settled,
          isA<JobFailed>(),
        );
      }
      expect(useCase.pendingApproval.value, isNull);
    });

    test(
      'unavailable and withdrawn requests never become remembered denials',
      () async {
        final useCase = useCaseWith();
        addTearDown(useCase.dispose);
        setup(useCase);
        for (final end in [
          useCase.approvalUnavailable,
          useCase.withdrawApproval,
        ]) {
          final job = await useCase.respond(invocation('/outside'), permit);
          end(useCase.pendingApproval.value!.id);
          expect(await job.settled, isA<JobFailed>());
        }
      },
    );

    test('a write grant also covers a read without a second prompt', () async {
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      when(
        () => sandboxes.evaluate('/one', mode: AccessMode.read),
      ).thenReturn(const AlreadyAllowed('/one'));
      final job = await useCase.respond(
        invocation('/one', tool: requestReadAccessName),
        permit,
      );
      expect(await job.settled, isA<JobSucceeded>());
      expect(useCase.pendingApproval.value, isNull);
    });

    test('disposal withdraws every unanswered job', () async {
      final useCase = useCaseWith(scope: GrantScope.session);
      setup(useCase);
      final first = await useCase.respond(invocation('/shared'), permit);
      final second = await useCase.respond(invocation('/other'), permit);
      final id = useCase.pendingApproval.value!.id;
      await useCase.dispose();
      useCase.answerApproval(id, allow: true);
      expect(await first.settled, isA<JobFailed>());
      expect(await second.settled, isA<JobFailed>());
      verifyNever(
        () => sandboxes.prepareGrant(any()),
      );
    });

    test('turning confinement off withdraws outstanding requests', () async {
      final useCase = useCaseWith();
      setup(useCase);
      final job = await useCase.respond(invocation('/shared'), permit);
      config['app.sandbox_agent_shell'] = false;
      expect(await job.settled, isA<JobFailed>());
      expect(useCase.pendingApproval.value, isNull);
      verify(() => sandboxes.configure(null)).called(1);
      verifyNever(
        () => sandboxes.prepareGrant(any()),
      );
      await useCase.dispose();
    });

    test('an approval racing with disable cannot persist a grant', () async {
      final useCase = useCaseWith();
      setup(useCase);
      final job = await useCase.respond(invocation('/shared'), permit);
      useCase.answerApproval(
        useCase.pendingApproval.value!.id,
        allow: true,
      );
      config['app.sandbox_agent_shell'] = false;
      expect(await job.settled, isA<JobFailed>());
      expect(config[_grantsKey], isEmpty);
      verifyNever(
        () => sandboxes.prepareGrant(any()),
      );
      await useCase.dispose();
    });

    test('a rapid disable and re-enable invalidates pending consent', () async {
      final useCase = useCaseWith();
      setup(useCase);
      final job = await useCase.respond(invocation('/cache'), permit);
      useCase.answerApproval(
        useCase.pendingApproval.value!.id,
        allow: true,
      );
      config['app.sandbox_agent_shell'] = false;
      config['app.sandbox_agent_shell'] = true;
      expect(await job.settled, isA<JobFailed>());
      expect(config[_grantsKey], isEmpty);
      await useCase.dispose();
    });

    test('fails a call with no path', () async {
      final useCase = useCaseWith();
      setup(useCase);

      final job = await useCase.respond(
        ToolCallInvocation(
          identity: const ToolCallIdentity(
            conversationId: 'c',
            agentId: 'primary',
            responseId: 'r',
            callId: 'call-1',
          ),
          toolName: requestWriteAccessName,
          outputPath: '/tmp/out',
          maxOutputChars: 4000,
          arguments: {'reason': 'because'},
        ),
        permit,
      );

      expect(await job.settled, isA<JobFailed>());
    });

    test('has nothing to ask while the sandbox is off', () async {
      final useCase = useCaseWith(enabled: false);
      setup(useCase);

      when(
        () => sandboxes.evaluate(any()),
      ).thenReturn(const AlreadyAllowed('~/.pub-cache'));
      final job = await useCase.respond(invocation('~/.pub-cache'), permit);

      expect(
        await job.settled,
        isA<JobSucceeded>().having(
          (o) => o.content,
          'content',
          contains('already allowed'),
        ),
      );
      expect(useCase.pendingApproval.value, isNull);
    });

    test('has nothing to ask for a directory already writable', () async {
      final useCase = useCaseWith();
      setup(useCase);

      when(
        () => sandboxes.evaluate(any()),
      ).thenReturn(const AlreadyAllowed('/work/build'));
      final job = await useCase.respond(invocation('/work/build'), permit);

      expect(await job.settled, isA<JobSucceeded>());
      expect(useCase.pendingApproval.value, isNull);
    });

    test('puts the normalized directory to the user', () async {
      final useCase = useCaseWith();
      setup(useCase);

      final pending = useCase.respond(invocation('~/.pub-cache/'), permit);
      await pumpEventQueue();

      expect(
        (useCase.pendingApproval.value! as FilesystemApproval).path,
        '/home/cow/.pub-cache',
      );
      expect(
        (useCase.pendingApproval.value! as FilesystemApproval).shownPath,
        '~/.pub-cache',
      );
      expect(useCase.pendingApproval.value?.agentId, 'primary');
      useCase.answerApproval(
        useCase.pendingApproval.value!.id,
        allow: false,
      );
      await pending;
    });

    test('takes a relative directory from the workspace', () async {
      final useCase = useCaseWith();
      setup(useCase);

      final pending = useCase.respond(invocation('../shared/cache'), permit);
      await pumpEventQueue();

      expect(
        (useCase.pendingApproval.value! as FilesystemApproval).path,
        '/shared/cache',
      );
      expect(
        (useCase.pendingApproval.value! as FilesystemApproval).shownPath,
        '/shared/cache',
      );
      useCase.answerApproval(
        useCase.pendingApproval.value!.id,
        allow: false,
      );
      await pending;
    });

    test('refuses the filesystem, the home directory, and secrets', () async {
      final useCase = useCaseWith();
      setup(useCase);

      for (final path in ['/', '~', '~/.ssh', '/home/cow/.aws/cli']) {
        when(
          () => sandboxes.evaluate(path),
        ).thenReturn(AccessDenied(path, 'protected'));
        final job = await useCase.respond(invocation(path), permit);
        expect(
          await job.settled,
          isA<JobFailed>().having(
            (o) => o.message,
            'message',
            contains('cannot be requested'),
          ),
          reason: path,
        );
      }
      expect(useCase.pendingApproval.value, isNull);
    });

    test(
      'a yes saves the directory, rebuilds the sandbox, and says so',
      () async {
        final useCase = useCaseWith();
        final plan = setup(useCase) as SandboxPlanned;

        final outcome = await ask(useCase, '~/.pub-cache', allow: true);

        expect(config[_grantsKey], ['/home/cow/.pub-cache']);
        final widened = (sandboxes.plan as SandboxPlanned).spec;
        expect(widened.writableRoots, [
          ...plan.spec.writableRoots,
          '/home/cow/.pub-cache',
        ]);
        expect(widened.readableRoots, contains('/home/cow/.pub-cache'));
        expect(
          outcome,
          isA<JobSucceeded>().having(
            (o) => o.content,
            'content',
            contains('/home/cow/.pub-cache'),
          ),
        );
        expect(useCase.pendingApproval.value, isNull);
      },
    );

    test('a yes adds to the directories already saved', () async {
      final useCase = useCaseWith(grants: const ['/home/cow/.cargo']);
      setup(useCase);

      await ask(useCase, '~/.pub-cache', allow: true);

      expect(config[_grantsKey], ['/home/cow/.cargo', '/home/cow/.pub-cache']);
    });

    test('failed persistence never widens the active sandbox', () async {
      final useCase = useCaseWith();
      setup(useCase);
      config.commitFailure = ConfigCommitFailed.readOnly;
      final outcome = await ask(useCase, '/shared', allow: true);
      expect(outcome, isA<JobFailed>());
      expect(config[_grantsKey], isEmpty);
      expect(
        (sandboxes.plan as SandboxPlanned).spec.writableRoots,
        isNot(contains('/shared')),
      );
      await useCase.dispose();
    });

    test('a yes the host would not consent to reads as declined', () async {
      final useCase = useCaseWith();
      setup(useCase);
      onGrant(
        const PolicyRejected('consent declined for /home/cow/.pub-cache'),
      );

      final outcome = await ask(useCase, '~/.pub-cache', allow: true);

      expect(
        outcome,
        isA<JobFailed>().having(
          (o) => o.message,
          'message',
          contains('consent declined for /home/cow/.pub-cache'),
        ),
      );
    });

    test('failed session grants never promise a saved permission', () async {
      final useCase = useCaseWith(scope: GrantScope.session);
      setup(useCase);
      onGrant(const PolicyRejected('acl: denied'));
      final outcome = await ask(useCase, '~/.pub-cache', allow: true);
      expect(config[_grantsKey], isEmpty);
      expect(
        outcome,
        isA<JobFailed>().having(
          (r) => r.message,
          'message',
          contains('for this session: acl: denied'),
        ),
      );
      await useCase.dispose();
    });

    test('a failed grant requires fresh consent', () async {
      final useCase = useCaseWith();
      setup(useCase);
      onGrant(const PolicyRejected('acl: denied'));

      final outcome = await ask(useCase, '~/.pub-cache', allow: true);

      expect(config[_grantsKey], isEmpty);
      expect(
        outcome,
        isA<JobFailed>().having(
          (o) => o.message,
          'message',
          allOf(contains('Fresh approval'), contains('acl: denied')),
        ),
      );
    });

    test('a no fails the call and is remembered for the session', () async {
      final useCase = useCaseWith();
      setup(useCase);

      final first = await ask(useCase, '~/.pub-cache', allow: false);
      verify(
        () => sandboxes.decline(AccessMode.write, '/home/cow/.pub-cache'),
      ).called(1);
      when(() => sandboxes.evaluate('~/.pub-cache')).thenReturn(
        const AccessDenied('/home/cow/.pub-cache', 'denied by sandbox policy'),
      );
      final again = await useCase.respond(invocation('~/.pub-cache'), permit);

      expect(
        first,
        isA<JobFailed>().having(
          (o) => o.message,
          'message',
          contains('declined'),
        ),
      );
      expect(
        await again.settled,
        isA<JobFailed>().having(
          (failed) => failed.message,
          'reason',
          allOf(contains('policy'), isNot(contains('user'))),
        ),
      );
      expect(useCase.pendingApproval.value, isNull);
      expect(config[_grantsKey], isEmpty);
      verifyNever(
        () => sandboxes.prepareGrant(any()),
      );
    });

    test('revoked approvals cannot become remembered denials', () async {
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      final dispatch = _Dispatch();
      when(() => dispatch.current).thenReturn(true);
      final job = await useCase.respond(invocation('/outside'), dispatch);
      final id = useCase.pendingApproval.value!.id;
      when(() => dispatch.current).thenReturn(false);
      useCase.answerApproval(id, allow: false);
      expect(await job.settled, isA<JobCanceled>());
      verifyNever(() => sandboxes.decline(any(), any()));
    });

    test(
      'withdrawal during warmup awaits restoration before settling',
      () async {
        final useCase = useCaseWith();
        addTearDown(useCase.dispose);
        setup(useCase);
        final warm = Completer<GrantPreparation>();
        final restore = Completer<PolicyChange>();
        when(
          () => sandboxes.prepareGrant(any()),
        ).thenAnswer((_) => warm.future);
        when(
          () => sandboxes.finishGrant(any(), any()),
        ).thenAnswer((_) => restore.future);
        final job = await useCase.respond(invocation('/outside'), permit);
        useCase.answerApproval(useCase.pendingApproval.value!.id, allow: true);
        await pumpEventQueue();
        job.stop();
        warm.complete(
          GrantCandidate(
            const SandboxSpec(workspaceRoot: '/'),
            const AccessTarget('/outside', '/outside', '/outside', 'id'),
            AccessMode.write,
          ),
        );
        await pumpEventQueue();
        expect(job.outcome, isNull);
        expect(config[_grantsKey], isEmpty);
        verifyNever(() => sandboxes.validateGrant(any()));
        restore.complete(const PolicyRejected('withdrawn'));
        expect(await job.settled, isA<JobCanceled>());
      },
    );

    test('an intervening checkout invalidates a warmed approval', () async {
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      final dispatch = _Dispatch();
      final checkout = Completer<void>();
      var calls = 0;
      when(() => dispatch.resumed).thenAnswer(
        (_) => ++calls == 1 ? Future<void>.value() : checkout.future,
      );
      when(() => dispatch.current).thenReturn(true);
      final job = await useCase.respond(invocation('/outside'), dispatch);
      useCase.answerApproval(useCase.pendingApproval.value!.id, allow: true);
      await pumpEventQueue();
      verify(() => sandboxes.prepareGrant(any())).called(1);
      expect(config[_grantsKey], isEmpty);
      when(() => dispatch.current).thenReturn(false);
      checkout.complete();
      expect(await job.settled, isA<JobCanceled>());
      expect(config[_grantsKey], isEmpty);
      verify(
        () => sandboxes.finishGrant(any(), any(that: isA<PolicyRejected>())),
      ).called(1);
    });

    test('withdrawal after publication does not undo policy', () async {
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      final finish = Completer<PolicyChange>();
      when(
        () => sandboxes.finishGrant(any(), any()),
      ).thenAnswer((_) => finish.future);
      final job = await useCase.respond(invocation('/outside'), permit);
      useCase.answerApproval(useCase.pendingApproval.value!.id, allow: true);
      await pumpEventQueue();
      expect(config[_grantsKey], ['/outside']);
      job.stop();
      finish.complete(const PolicyApplied());
      expect(await job.settled, isA<JobSucceeded>());
      expect(config[_grantsKey], ['/outside']);
    });

    test(
      'gate rejection does not publish even after a successful warmup',
      () async {
        final useCase = useCaseWith();
        addTearDown(useCase.dispose);
        setup(useCase);
        when(
          () => sandboxes.validateGrant(any()),
        ).thenReturn(const PolicyRejected('target changed'));
        expect(await ask(useCase, '/outside', allow: true), isA<JobFailed>());
        expect(config[_grantsKey], isEmpty);
      },
    );

    test('withdrawal releases an approval waiting on dispatch', () async {
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      final dispatch = _Dispatch();
      when(() => dispatch.resumed).thenAnswer((_) => Completer<void>().future);
      when(() => dispatch.current).thenReturn(true);
      final job = await useCase.respond(invocation('/outside'), dispatch);
      final id = useCase.pendingApproval.value!.id;
      useCase.answerApproval(id, allow: true);
      await pumpEventQueue();
      useCase.withdrawApproval(id);
      expect(await job.settled, isA<JobCanceled>());
      verifyNever(() => sandboxes.prepareGrant(any()));
    });

    test('an uncertain publication is reported to the policy owner', () async {
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      when(
        () => sandboxes.validateGrant(any()),
      ).thenThrow(StateError('failed'));
      expect(await ask(useCase, '/outside', allow: true), isA<JobFailed>());
      verify(
        () =>
            sandboxes.finishGrant(any(), any(that: isA<PublicationUnknown>())),
      ).called(1);
      expect(config[_grantsKey], isEmpty);
    });

    test('stopping the call withdraws the ask without a no', () async {
      final useCase = useCaseWith();
      setup(useCase);

      final job = await useCase.respond(invocation('~/.pub-cache'), permit);
      job.stop();
      await pumpEventQueue();

      expect(job.outcome, isA<JobCanceled>());
      expect(useCase.pendingApproval.value, isNull);

      final again = useCase.respond(invocation('~/.pub-cache'), permit);
      await pumpEventQueue();
      expect(useCase.pendingApproval.value, isNotNull);
      useCase.answerApproval(
        useCase.pendingApproval.value!.id,
        allow: false,
      );
      await again;
    });

    test('puts asks to the user one at a time, in order', () async {
      final useCase = useCaseWith();
      setup(useCase);
      final seen = <String?>[];
      final sub = useCase.pendingApproval
          .map((request) => (request as FilesystemApproval?)?.path)
          .listen(seen.add);

      final first = useCase.respond(invocation('~/.pub-cache'), permit);
      final second = useCase.respond(invocation('~/.cargo'), permit);
      await pumpEventQueue();
      useCase.answerApproval(
        useCase.pendingApproval.value!.id,
        allow: true,
      );
      await pumpEventQueue();
      useCase.answerApproval(
        useCase.pendingApproval.value!.id,
        allow: true,
      );
      await Future.wait([first, second]);
      await pumpEventQueue();

      expect(seen, [null, '/home/cow/.pub-cache', '/home/cow/.cargo', null]);
      await sub.cancel();
    });
  });

  test('dispose closes what it publishes', () async {
    final useCase = useCaseWith();

    await useCase.dispose();

    expect(useCase.pendingApproval.value, isNull);
    expect(await useCase.grantsForgotten.toList(), isEmpty);
  });

  group('the sandbox commands', () {
    setUp(() {
      when(
        () => sandboxes.reset(),
      ).thenAnswer((_) async => const PolicyApplied());
    });

    Command command(SandboxUseCase useCase, String id) =>
        useCase.commands.singleWhere((c) => c.id == id);

    Command resetCommand(SandboxUseCase useCase) =>
        command(useCase, 'sandbox.reset');

    Command forgetCommand(SandboxUseCase useCase) =>
        command(useCase, 'sandbox.forgetWriteGrants');

    test('only the admin command requests parent access', () async {
      when(
        () => sandboxes.initialize(SandboxSetup.withParentAccess),
      ).thenAnswer((_) async {});
      enabledState = const SandboxAwaitingInitialization();
      final useCase = useCaseWith();
      addTearDown(useCase.dispose);
      setup(useCase);
      final admin = command(useCase, 'sandbox.initializeWithParentAccess');
      expect(await admin.availability.first, isA<Available>());
      expect(await admin.flow.invoke(const Answers.empty()), isA<CommandRan>());
      readiness.add(
        const SandboxInitializationFailed(
          'administrator approval declined',
          canRequestParentAccess: true,
        ),
      );
      expect(await admin.availability.first, isA<Available>());
      readiness.add(const SandboxInitializationFailed('invalid policy'));
      expect(await admin.availability.first, isA<Unavailable>());
      readiness.add(const SandboxReady());
      expect(await admin.availability.first, isA<Unavailable>());
      expect(
        await admin.flow.invoke(const Answers.empty()),
        isA<CommandRejected>(),
      );
      verify(
        () => sandboxes.initialize(SandboxSetup.withParentAccess),
      ).called(1);
      verifyNever(sandboxes.initialize);
    });

    test('adding parents rechecks eligibility before requesting UAC', () async {
      final useCase = useCaseWith(sandboxModel: SandboxPlatformModel.windows);
      addTearDown(useCase.dispose);
      setup(useCase);
      when(sandboxes.canAddParentAccess).thenAnswer((_) async => true);
      when(
        () => sandboxes.initialize(SandboxSetup.withParentAccess),
      ).thenAnswer((_) async {});
      final add = command(useCase, 'sandbox.addParentAccess');
      expect(await add.availability.first, isA<Available>());
      expect(await add.flow.invoke(const Answers.empty()), isA<CommandRan>());
      when(sandboxes.canAddParentAccess).thenAnswer((_) async => false);
      expect(await add.availability.first, isA<Unavailable>());
      expect(
        await add.flow.invoke(const Answers.empty()),
        isA<CommandRejected>(),
      );
      verify(
        () => sandboxes.initialize(SandboxSetup.withParentAccess),
      ).called(1);
    });

    test('skip leaves setup available later and stops offering skip', () async {
      enabledState = const SandboxAwaitingInitialization();
      final useCase = useCaseWith();
      setup(useCase);
      final skip = command(useCase, 'sandbox.skip');
      final initialize = command(useCase, 'sandbox.initialize');
      expect(await skip.availability.first, isA<Available>());
      expect(await initialize.availability.first, isA<Available>());
      expect(await skip.flow.invoke(const Answers.empty()), isA<CommandRan>());
      verify(sandboxes.skipInitialization).called(1);
      verifyNever(sandboxes.initialize);
      readiness.add(const SandboxInitializationSkipped());
      expect(await skip.availability.first, isA<Unavailable>());
      expect(await initialize.availability.first, isA<Available>());
      await useCase.dispose();
    });

    test(
      'the palette closes while setup continues and allows retry on failure',
      () async {
        final preparing = Completer<void>();
        when(sandboxes.initialize).thenAnswer((_) => preparing.future);
        enabledState = const SandboxAwaitingInitialization();
        final useCase = useCaseWith();
        setup(useCase);
        final initialize = command(useCase, 'sandbox.initialize');
        expect(
          await initialize.flow.invoke(const Answers.empty()),
          isA<CommandRan>(),
        );
        verify(sandboxes.initialize).called(1);
        for (final state in const [
          SandboxPreparingHost(),
          SandboxProvisioning(),
          SandboxReady(),
          SandboxDisabled(),
        ]) {
          readiness.add(state);
          expect(await initialize.availability.first, isA<Unavailable>());
          expect(
            await initialize.flow.invoke(const Answers.empty()),
            isA<CommandRejected>(),
          );
        }
        verifyNever(sandboxes.initialize);
        preparing.complete();
        readiness.add(const SandboxInitializationFailed('denied'));
        expect(await initialize.availability.first, isA<Available>());
        expect(
          await command(useCase, 'sandbox.skip').availability.first,
          isA<Unavailable>(),
        );
        await useCase.dispose();
      },
    );

    test(
      'stay registered and follow the toggle from a disabled start',
      () async {
        final useCase = useCaseWith(enabled: false);
        setup(useCase);
        final reset = resetCommand(useCase);
        final forget = forgetCommand(useCase);
        final changes = expectLater(
          reset.availability,
          emitsInOrder([
            isA<Unavailable>(),
            isA<Available>(),
            isA<Unavailable>(),
          ]),
        );
        expect(await forget.availability.first, isA<Unavailable>());
        clearInteractions(sandboxes);
        config.setAll({
          'app.sandbox_agent_shell': true,
          'app.sandbox_network_tier': NetworkTier.local,
        });
        await pumpEventQueue();
        final next = sandboxes.plan as SandboxPlanned;
        expect(next.spec.network, NetworkTier.local);
        expect(await forget.availability.first, isA<Available>());
        config['app.sandbox_agent_shell'] = false;
        await changes;
        expect(
          await reset.flow.invoke(const Answers.empty()),
          isA<CommandRejected>(),
        );
        verify(() => sandboxes.configure(null)).called(1);
        await useCase.dispose();
      },
    );

    test('reset warns about the wait on Windows, where the walk is long', () {
      final windows = useCaseWith(sandboxModel: SandboxPlatformModel.windows);
      setup(windows);
      expect(
        resetCommand(windows).flow.running,
        'Resetting the Windows sandbox. This can take a while. Please be '
        'patient.',
      );

      final posix = useCaseWith();
      setup(posix);
      expect(resetCommand(posix).flow.running, 'Resetting the sandbox…');
    });

    test('are available when ready or failed, not mid-initialization', () {
      final useCase = useCaseWith();
      setup(useCase);

      for (final command in [resetCommand(useCase), forgetCommand(useCase)]) {
        expect(
          command.availability,
          emitsInOrder([
            isA<Available>(),
            isA<Unavailable>(),
            isA<Unavailable>(),
            isA<Unavailable>(),
            isA<Unavailable>(),
            isA<Available>(),
          ]),
        );
      }

      readiness
        ..add(const SandboxAwaitingInitialization())
        ..add(const SandboxInitializationSkipped())
        ..add(const SandboxPreparingHost())
        ..add(const SandboxProvisioning())
        ..add(const SandboxInitializationFailed('no'));
    });

    test('reset succeeds when the sandbox is ready again', () async {
      final useCase = useCaseWith();
      setup(useCase);

      final result = await resetCommand(
        useCase,
      ).flow.invoke(const Answers.empty());

      expect(result, isA<CommandRan>());
      verify(() => sandboxes.reset()).called(1);
    });

    test('reset succeeds when Windows asks for setup again', () async {
      final useCase = useCaseWith(sandboxModel: SandboxPlatformModel.windows);
      addTearDown(useCase.dispose);
      setup(useCase);
      when(sandboxes.reset).thenAnswer((_) async {
        readiness.add(const SandboxAwaitingInitialization());
        return const PolicyApplied();
      });

      final reset = resetCommand(useCase);
      expect(await reset.flow.invoke(const Answers.empty()), isA<CommandRan>());
      expect(await reset.availability.first, isA<Unavailable>());
      verifyNever(() => sandboxes.initialize());
    });

    test('reset is rejected when invoked mid-initialization', () async {
      enabledState = const SandboxProvisioning();
      final useCase = useCaseWith();
      setup(useCase);

      final result = await resetCommand(
        useCase,
      ).flow.invoke(const Answers.empty());

      expect(
        result,
        isA<CommandRejected>().having(
          (r) => r.reason,
          'reason',
          contains('initializing'),
        ),
      );
      verifyNever(() => sandboxes.reset());
    });

    test(
      'forget clears the saved directories, forgets the noes, and rebuilds '
      'the sandbox with the current network tier',
      () async {
        final useCase = useCaseWith(grants: const ['/home/cow/.pub-cache']);
        final plan = setup(useCase) as SandboxPlanned;
        config['app.sandbox_network_tier'] = NetworkTier.none;
        await pumpEventQueue();
        final told = <GrantsForgotten>[];
        final sub = useCase.grantsForgotten.listen(told.add);

        final result = await forgetCommand(
          useCase,
        ).flow.invoke(const Answers.empty());

        expect(result, isA<CommandRan>());
        expect(config[_grantsKey], isNull);
        await pumpEventQueue();
        expect(told, [
          const GrantsForgotten(paths: ['/home/cow/.pub-cache']),
        ]);
        await sub.cancel();
        final base = (sandboxes.plan as SandboxPlanned).spec;
        expect(base.writableRoots, isNot(contains('/home/cow/.pub-cache')));
        expect(base.workspaceRoot, plan.spec.workspaceRoot);
        expect(base.network, NetworkTier.none);
      },
    );

    test(
      'forget reads preserves writes and reports the selected access',
      () async {
        final useCase = useCaseWith(grants: const ['/write']);
        addTearDown(useCase.dispose);
        setup(useCase);
        const read = ReadGrant('/file', TargetKind.file);
        config.set(useCase.configKeys.sandboxReadGrants.global, [read]);
        final notice = useCase.grantsForgotten.first;
        final result = await command(
          useCase,
          'sandbox.forgetReadGrants',
        ).flow.invoke(const Answers.empty());
        expect(result, isA<CommandRan>());
        expect(
          config.resolve(useCase.configKeys.sandboxReadGrants.global),
          isEmpty,
        );
        expect(config[_grantsKey], ['/write']);
        expect((await notice).mode, AccessMode.read);
        verify(() => sandboxes.forget(mode: AccessMode.read)).called(1);
      },
    );

    test('a failed revocation never reports forgotten grants', () async {
      final useCase = useCaseWith(grants: const ['/old']);
      setup(useCase);
      when(
        () => sandboxes.forget(mode: any(named: 'mode')),
      ).thenAnswer((_) async => const PolicyRejected('denied'));
      final forgotten = useCase.grantsForgotten.toList();
      expect(
        await forgetCommand(useCase).flow.invoke(const Answers.empty()),
        isA<CommandRejected>(),
      );
      await useCase.dispose();
      expect(await forgotten, isEmpty);
    });

    test('a reset that cannot start preserves readiness', () async {
      final useCase = useCaseWith();
      setup(useCase);
      when(sandboxes.reset).thenAnswer((_) async => const ResetBlocked('busy'));
      final result = await resetCommand(
        useCase,
      ).flow.invoke(const Answers.empty());
      expect(
        result,
        isA<CommandRejected>().having((r) => r.reason, 'reason', 'busy'),
      );
      expect(readiness.value, isA<SandboxReady>());
    });

    test('failed reset reports the host failure', () async {
      final useCase = useCaseWith();
      setup(useCase);
      when(sandboxes.reset).thenAnswer(
        (_) async {
          readiness.add(const SandboxInitializationFailed('denied'));
          return const PolicyApplied();
        },
      );
      expect(
        await resetCommand(useCase).flow.invoke(const Answers.empty()),
        isA<CommandRejected>(),
      );
      await useCase.dispose();
    });

    test('forget is rejected when invoked mid-initialization', () async {
      enabledState = const SandboxProvisioning();
      final useCase = useCaseWith();
      setup(useCase);

      final result = await forgetCommand(
        useCase,
      ).flow.invoke(const Answers.empty());

      expect(result, isA<CommandRejected>());
      verifyNever(() => sandboxes.forget());
    });

    test(
      'failed persistence leaves the saved and active writes intact',
      () async {
        final useCase = useCaseWith(grants: const ['/shared']);
        setup(useCase);
        config.commitFailure = ConfigCommitFailed.write;
        final result = await forgetCommand(
          useCase,
        ).flow.invoke(const Answers.empty());
        expect(result, isA<CommandRejected>());
        expect(config[_grantsKey], ['/shared']);
        verifyNever(() => sandboxes.forget());
        await useCase.dispose();
      },
    );
  });
}

BehaviorSubject<T> _seeded<T>(T value) {
  final subject = BehaviorSubject<T>.seeded(value);
  addTearDown(subject.close);
  return subject;
}
