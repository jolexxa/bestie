import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:process_host/process_host.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockShellRepository extends Mock implements ShellRepository {}

class _Outputs extends Mock implements ToolOutputAccess {}

class _Dispatch extends Mock implements ToolDispatch {}

final _layout = ConversationLayout(conversationsDir: '/out', path: p.posix);

/// Where the call [callId] of [agentId] in [conversationId] writes.
String _outputPath(
  String callId, {
  String agentId = 'agent-1',
  String conversationId = 'conversation-1',
}) => _layout.toolOutput(
  ToolCallIdentity(
    conversationId: conversationId,
    agentId: agentId,
    responseId: 'r',
    callId: callId,
  ),
);

class _MockTerminalHost extends Mock implements TerminalHost {}

class _MockSandboxRepository extends Mock implements SandboxRepository {}

class _FakeSandbox implements Sandbox {}

class _MockDiagnostics extends Mock implements SandboxRuntimeDiagnostics {}

/// A sandbox holding writes to `/work`, as the suspector reads it.
class _FakeConfinedSandbox implements ConfinedSandbox {
  @override
  SandboxEnforcement get enforcement => const SandboxEnforcement(
    enforced: {SandboxCapability.filesystemWrite},
    network: NetworkConfined(NetworkTier.all),
    backend: 'test',
    writableRoots: ['/work'],
    deniedReads: ['/work/secret'],
  );
}

class _MockAgentTerminal extends Mock implements AgentTerminal {}

class _FakeScreen extends Fake implements Screen {}

/// A driven single-use shell: [session] under test, [exiting] to end its child.
class _LiveShell {
  _LiveShell(this.session, this.exiting);

  final SingleUseShell session;
  final Completer<ProcessExit> exiting;
}

/// The arguments a `bash_read` resolved to on the repository.
class _ReadArgs {
  _ReadArgs(this.path, this.length, this.at);

  final String path;
  final int length;
  final int at;
}

/// Answers the two shell parameters by key, so a test can say what the config
/// holds without standing up a whole config stack.
class _StubConfig implements ConfigKeyResolver {
  _StubConfig({required this.scrollbackMb, required this.inspectorHistory});

  final int scrollbackMb;
  final int inspectorHistory;

  int _valueOf(ConfigAddressBase address) =>
      address.key.id == 'app.shell_scrollback_mb'
      ? scrollbackMb
      : inspectorHistory;

  @override
  Resolved<Object?> inspectBase(ConfigAddressBase address) => Resolved<Object?>(
    value: _valueOf(address),
    source: address,
  );

  @override
  Resolved<T> inspect<T>(ConfigAddress<T> address) => Resolved<T>(
    value: _valueOf(address) as T,
    source: address,
  );

  @override
  Object? resolveBase(ConfigAddressBase address) => inspectBase(address).value;

  @override
  T resolve<T>(ConfigAddress<T> address) => inspect(address).value;

  @override
  ConfigMap readMap(ConfigMapCollection collection) => const {};
}

extension on Command {
  CommandFlow get flow => body as CommandFlow;
}

class _Recording extends Mock implements ShellRecording {}

void main() {
  final permit = _Dispatch();
  when(() => permit.current).thenReturn(true);
  when(() => permit.resumed).thenAnswer((_) async {});
  registerFallbackValue(_Recording());
  const environment = ShellEnvironment(
    workingDirectory: '/home/cow',
    userland: ShellUserland(
      binDir: '/opt/bestie/bin',
      shellPath: '/opt/bestie/bin/brush',
      executables: ShellExecutables.posix,
    ),
    hostEnvironment: {'PATH': '/usr/bin'},
    homeDir: '/home/cow',
  );

  final scrollbackMb = ConfigKey<int>(
    id: 'app.shell_scrollback_mb',
    path: const ['app', 'shellScrollbackMb'],
    codec: ConfigCodecs.integers,
    defaultValue: () => 10000,
    field: const NumericField(
      label: 'Scrollback',
      description: 'MB.',
      min: 1,
      max: 100000,
      step: 1,
    ),
  );

  final inspectorHistory = ConfigKey<int>(
    id: 'tools.inspector_history',
    path: const ['tools', 'inspectorHistory'],
    codec: ConfigCodecs.integers,
    defaultValue: () => 8,
    field: const NumericField(
      label: 'Inspector History',
      description: 'Count.',
      min: 0,
      max: 64,
      step: 1,
    ),
  );

  final shellConfigKeys = ShellConfigKeys(
    scrollbackMb: scrollbackMb,
    inspectorHistory: inspectorHistory,
  );

  late _MockShellRepository repository;
  late _MockSandboxRepository sandboxes;
  late ApprovalRepository approvals;
  late _Outputs outputs;
  late String conversation;
  late Set<String> running;
  late Set<String> revoked;

  /// Where reaped shells have left their records, which is what makes a call
  /// readable once its shell is gone.
  late Set<String> onDisk;

  /// How much each record takes on disk, by path; null is no record at all.
  late int? Function(String path) extentOf;

  /// The history page the repository hands back when it reaps a shell.
  late ShellHistoryPage stored;

  /// A real interactive shell over a pending host.
  InteractiveShell interactiveShell({String id = 'shell:0'}) =>
      InteractiveShell(
        id: id,
        host: _hostAnswering(() => Completer<TerminalSpawnResult>().future),
        request: _agentRequest,
      );

  setUpAll(() {
    registerFallbackValue(
      const ShellSessionRequest(
        workingDirectory: '/home/cow',
        rows: 1,
        cols: 1,
        scrollbackBytes: 0 * 4096,
        environment: <String, String>{},
      ),
    );
    registerFallbackValue(ShellLaunchMode.login);
  });

  setUp(() {
    repository = _MockShellRepository();
    when(() => repository.prepareRecording(any())).thenAnswer((call) async {
      final recording = _Recording();
      when(
        () => recording.path,
      ).thenReturn(call.positionalArguments.single as String);
      when(recording.close).thenAnswer((_) async {});
      return recording;
    });
    sandboxes = _MockSandboxRepository();
    approvals = ApprovalRepository();
    addTearDown(approvals.dispose);
    outputs = _Outputs();
    conversation = 'conversation-1';
    running = {};
    revoked = {};
    onDisk = {};
    extentOf = (path) => onDisk.contains(path) ? stored.body.text.length : null;
    ToolOutput? selected(Invocation invocation) {
      final args = invocation.positionalArguments.cast<String>();
      final identity = ToolCallIdentity(
        conversationId: conversation,
        agentId: args.first,
        responseId: 'r',
        callId: args.last,
      );
      final path = _layout.toolOutput(identity);
      if (revoked.contains(args.last) ||
          !running.contains(path) && !onDisk.contains(path)) {
        return null;
      }
      return ToolOutput(
        identity: identity,
        toolName: bashName,
        evidenceId: 'evidence-${args.last}',
        readableBytes: extentOf(path),
      );
    }

    when(() => outputs.newest).thenReturn([]);
    when(
      () => outputs.lookup(
        any(),
        any(),
        kind: ToolOutputKind.shell,
        reader: any(named: 'reader'),
      ),
    ).thenAnswer(selected);
    when(() => outputs.watch(any(), any())).thenAnswer(
      (invocation) => Stream.value(selected(invocation)),
    );
    when(() => repository.historyExtent(any())).thenAnswer(
      (invocation) async =>
          extentOf(invocation.positionalArguments.single as String),
    );
    when(
      () => sandboxes.confine(),
    ).thenAnswer((_) async => const Unconfined());
    final shell = interactiveShell();
    when(() => repository.open(any())).thenReturn(shell);
    when(() => repository.runningSingleUseShells).thenReturn(0);
    when(() => repository.sessions).thenReturn(const []);
    when(
      () => repository.sessionsStream,
    ).thenAnswer((_) => const Stream.empty());
  });

  void enter(String id, {List<String> bashCalls = const []}) {
    conversation = id;
    final newest = <ToolOutput>[];
    for (final callId in bashCalls) {
      final path = _outputPath(
        callId,
        agentId: primaryAgentSessionId,
        conversationId: id,
      );
      onDisk.add(path);
      newest.add(
        outputs.lookup(
          primaryAgentSessionId,
          callId,
          kind: ToolOutputKind.shell,
        )!,
      );
    }
    when(() => outputs.newest).thenReturn(newest);
  }

  ShellUseCase useCaseWith({
    bool allowOutside = true,
    int scrollbackMbValue = 32,
    int inspectorHistoryValue = 8,
  }) => ShellUseCase(
    repository: repository,
    environment: environment,
    config: _StubConfig(
      scrollbackMb: scrollbackMbValue,
      inspectorHistory: inspectorHistoryValue,
    ),
    configKeys: shellConfigKeys,
    sandboxes: sandboxes,
    approvals: approvals,
    allowUnsandboxedRequests: allowOutside,
    outputs: outputs,
    layout: _layout,
  );

  WorkspaceShellUseCase workspace({int scrollbackMbValue = 32}) =>
      WorkspaceShellUseCase(
        repository: repository,
        environment: environment,
        config: _StubConfig(
          scrollbackMb: scrollbackMbValue,
          inspectorHistory: 8,
        ),
        configKeys: shellConfigKeys,
      );

  ShellSessionRequest openedRequest() =>
      verify(() => repository.open(captureAny())).captured.single
          as ShellSessionRequest;

  /// The request the use case opened an agent shell with.
  ShellSessionRequest agentRequestUsed() =>
      verify(
            () => repository.openSingleUse(
              captureAny(),
              recording: any(named: 'recording'),
              endingChars: any(named: 'endingChars'),
            ),
          ).captured.single
          as ShellSessionRequest;

  /// A real single-use shell over a mocked host. Completing [exiting] ends it;
  /// [stored] settles its history page on exit or close, as the repository
  /// would, handing [handover] over with it as the screen it ended on.
  _LiveShell liveShell({
    String id = 'shell:0',
    RecordedShell? handover,
    bool released = true,
  }) {
    final exiting = Completer<ProcessExit>();
    final ending = Completer<SingleUseShellEnd>();
    final terminal = _MockAgentTerminal();
    when(
      () => terminal.screenChanges,
    ).thenAnswer((_) => const Stream<void>.empty());
    when(() => terminal.exit).thenAnswer((_) => exiting.future);
    when(() => terminal.pid).thenAnswer((_) async => 4242);
    when(terminal.kill).thenAnswer((_) async => true);
    when(terminal.close).thenAnswer((_) async {});
    when(() => terminal.screen).thenReturn(_FakeScreen());

    final session = SingleUseShell(
      id: id,
      host: _hostAnswering(() async => TerminalSpawnSucceeded(terminal)),
      request: _agentRequest,
      end: ending.future,
    );
    String? recordingAt;
    void reap() {
      if (ending.isCompleted) return;
      final path = recordingAt;
      if (path != null) {
        running.remove(path);
        onDisk.add(path);
      }
      ending.complete(
        SingleUseShellEnd(page: stored, replay: handover, released: released),
      );
    }

    unawaited(session.settled.then((_) => reap()));
    when(
      () => repository.openSingleUse(
        any(),
        recording: any(named: 'recording'),
        endingChars: any(named: 'endingChars'),
      ),
    ).thenAnswer((invocation) async {
      recordingAt =
          (invocation.namedArguments[#recording] as ShellRecording).path;
      running.add(recordingAt!);
      return session;
    });
    when(() => repository.close(id)).thenAnswer((_) async {
      reap();
      return stored;
    });
    return _LiveShell(session, exiting);
  }

  /// What the repository answers for any history put back on a terminal.
  void stubStored(String ansi) {
    when(
      () => repository.recordedShellFor(
        any(),
        readableBytes: any(named: 'readableBytes'),
        rows: any(named: 'rows'),
        cols: any(named: 'cols'),
        scrollbackBytes: any(named: 'scrollbackBytes'),
      ),
    ).thenAnswer((_) async => ReplayReady(_surfaceOf(ansi)));
  }

  void expectNoParse() => verifyNever(
    () => repository.recordedShellFor(
      any(),
      readableBytes: any(named: 'readableBytes'),
      rows: any(named: 'rows'),
      cols: any(named: 'cols'),
      scrollbackBytes: any(named: 'scrollbackBytes'),
    ),
  );

  /// The records put back on a terminal, in order.
  List<String> parsedPaths() => verify(
    () => repository.recordedShellFor(
      captureAny(),
      readableBytes: any(named: 'readableBytes'),
      rows: any(named: 'rows'),
      cols: any(named: 'cols'),
      scrollbackBytes: any(named: 'scrollbackBytes'),
    ),
  ).captured.cast<String>();

  /// How often a record was put back on a terminal.
  int parses() => parsedPaths().length;

  void stubHistory(ShellHistoryPage page) => stored = page;

  test('holds what it was built with', () {
    final useCase = useCaseWith();

    expect(useCase.repository, same(repository));
    expect(useCase.environment, same(environment));
    expect(useCase.configKeys.scrollbackMb, same(scrollbackMb));
  });

  group('openUserShell', () {
    test('opens a user shell at the size it was given', () {
      workspace().openUserShell(rows: 40, cols: 120);

      final request = openedRequest();
      expect(request.rows, 40);
      expect(request.cols, 120);
      expect(request.arguments, isEmpty);
    });

    test('returns the session the repository tracked', () {
      final session = interactiveShell();
      when(() => repository.open(any())).thenReturn(session);

      expect(workspace().openUserShell(rows: 1, cols: 1), same(session));
    });
  });

  group('scrollback', () {
    test('reads the configured value rather than a baked-in one', () {
      workspace(scrollbackMbValue: 250).openUserShell(rows: 24, cols: 80);

      expect(openedRequest().scrollbackBytes, 250 << 20);
    });

    test('re-reads it for each session, so a change takes effect', () {
      // Changing the setting applies to shells opened afterwards, which
      // only holds if nothing cached the first answer.
      workspace(scrollbackMbValue: 100).openUserShell(rows: 24, cols: 80);
      workspace(scrollbackMbValue: 900).openUserShell(rows: 24, cols: 80);

      final requests = verify(
        () => repository.open(captureAny()),
      ).captured.cast<ShellSessionRequest>();
      expect(requests.map((r) => r.scrollbackBytes), [100 << 20, 900 << 20]);
    });

    test('gives an agent shell the same history as the user', () async {
      final shell = liveShell();

      await useCaseWith(scrollbackMbValue: 42).respond(_invocation(), permit);
      shell.exiting.complete(const ProcessExited(0));

      expect(agentRequestUsed().scrollbackBytes, 42 << 20);
    });
  });

  group('roster', () {
    const user = ShellSessionSummary(
      workingDirectory: '/home/cow',
      id: 'shell:0',
      title: 'brush',
      status: ShellSessionStatus.running,
      kind: ShellSessionKind.interactive,
    );
    const agent = ShellSessionSummary(
      workingDirectory: '/home/cow',
      id: 'shell:1',
      title: 'ls',
      status: ShellSessionStatus.running,
      kind: ShellSessionKind.singleUse,
    );

    test('userShells keeps only the shells the user drives', () {
      when(() => repository.sessions).thenReturn(const [user, agent]);

      expect(workspace().userShells, [user]);
    });

    test('userShellsStream filters each published roster', () {
      when(
        () => repository.sessionsStream,
      ).thenAnswer((_) => Stream.value(const [agent, user]));

      expect(workspace().userShellsStream, emits([user]));
    });

    test('resolves a session through the repository', () {
      final session = interactiveShell();
      when(() => repository.sessionFor('shell:0')).thenReturn(session);

      expect(workspace().sessionFor('shell:0'), same(session));
    });
  });

  test('closes through the repository', () async {
    await workspace().close('shell:0');

    verify(() => repository.close('shell:0')).called(1);
  });

  group('close terminal command', () {
    const user = ShellSessionSummary(
      workingDirectory: '/home/cow',
      id: 'shell:0',
      title: 'brush',
      status: ShellSessionStatus.running,
      kind: ShellSessionKind.interactive,
    );

    Command command(WorkspaceShellUseCase useCase) =>
        useCase.commands.firstWhere((c) => c.id == 'shell.closeTerminal');

    Future<Availability> firstGate(Command command) async {
      final gates = <Availability>[];
      final sub = command.availability.listen(gates.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(Duration.zero);
      return gates.first;
    }

    test('is unavailable when no terminal is open', () async {
      final gate = await firstGate(command(workspace()));
      expect(gate, isA<Unavailable>());
      expect((gate as Unavailable).reason, 'no open terminal');
    });

    test('offers the open user shells and closes the chosen one', () async {
      final session = interactiveShell();
      when(() => repository.sessions).thenReturn(const [user]);
      when(() => repository.sessionFor('shell:0')).thenReturn(session);
      when(() => repository.close('shell:0')).thenAnswer(
        (_) async =>
            ShellHistoryPage.empty(at: 0, totalChars: 0, totalLines: 0),
      );
      final useCase = workspace();
      final cmd = command(useCase);
      expect(await firstGate(cmd), isA<Available>());

      final param =
          cmd.flow.next(const Answers.empty())! as ChoiceParam<String>;
      final options = await param.options.first;
      expect(options.single.value, 'shell:0');
      expect(options.single.label, 'brush');

      final answers = const Answers.empty().put(param.key, 'shell:0');
      expect(cmd.flow.next(answers), isNull);
      expect(await cmd.flow.invoke(answers), isA<CommandRan>());
      verify(() => repository.close('shell:0')).called(1);
    });

    test('rejects a terminal that is already gone', () async {
      when(() => repository.sessionFor('shell:0')).thenReturn(null);
      final answers = const Answers.empty().put(
        const ParamKey<String>('shellSessionId'),
        'shell:0',
      );
      expect(
        await command(workspace()).flow.invoke(answers),
        isA<CommandRejected>(),
      );
    });
  });

  /// The outcome of a call driven past the yield window and then settled,
  /// which is how a report rather than an answer comes to be composed. The
  /// shell shares the call's fake zone, so it settles on elapsed time.
  JobOutcome reportOf({ProcessExit exit = const ProcessExited(0)}) {
    JobOutcome? reported;
    fakeAsync((async) {
      final shell = liveShell();
      unawaited(
        useCaseWith().respond(_invocation(), permit).then((job) {
          unawaited(job.settled.then((got) => reported = got));
        }),
      );
      async.elapse(agentShellYieldWindow + const Duration(seconds: 1));
      shell.exiting.complete(exit);
      async.elapse(const Duration(seconds: 1));
    });
    return reported!;
  }

  /// A use case that has run `call-1` through to its exit, which is what
  /// makes that call's output readable by id.
  Future<ShellUseCase> afterACall() async {
    final shell = liveShell();
    final useCase = useCaseWith();
    final job = await useCase.respond(_invocation(), permit);
    shell.exiting.complete(const ProcessExited(0));
    await job.settled;
    return useCase;
  }

  setUp(() {
    stored = _stored('hello');
    when(() => repository.close(any())).thenAnswer((_) async => stored);
  });

  group('single command approval', () {
    const directory = '/home/cow';
    const context = CommandContext(
      SandboxPlanned(spec: SandboxSpec(workspaceRoot: directory)),
      AccessTarget(directory, directory, directory, 'original'),
      1,
    );
    PreparedInvocation prepare() => useCaseWith().prepare(
      _invocation(
        command: ' ls\necho hi ',
        exclusive: true,
        options: {'unsandboxed': true, 'reason': 'test runtime'},
      ),
      permit,
    )!;
    setUp(() {
      when(() => sandboxes.commandContext(directory)).thenReturn(context);
    });

    test('rejects malformed options without asking', () async {
      for (final options in [
        {'unsandboxed': true},
        {'unsandboxed': 1},
        {'unsandboxed': true, 'reason': ' '},
      ]) {
        final plan = useCaseWith().prepare(
          _invocation(options: options),
          permit,
        )!;
        expect(await plan.authorize(), isA<JobFailed>());
        expect(approvals.head.value, isNull);
      }
    });

    test('cancellation closes a recording prepared after permission', () async {
      final plan = prepare();
      final decision = plan.authorize();
      approvals.answer(approvals.head.value!.id, allow: true);
      expect(await decision, isNull);
      final recording = _Recording();
      when(recording.close).thenAnswer((_) async {});
      when(() => repository.prepareRecording(any())).thenAnswer((_) async {
        plan.cancel();
        return recording;
      });
      expect(await (await plan.launch()).settled, isA<JobFailed>());
      verify(recording.close).called(1);
    });

    test(
      'cancellation while waiting for confinement releases the recording',
      () async {
        final plan = useCaseWith().prepare(_invocation(), permit)!;
        expect(await plan.authorize(), isNull);
        when(sandboxes.confine).thenAnswer((_) async {
          plan.cancel();
          return const Unconfined();
        });
        expect(await (await plan.launch()).settled, isA<JobFailed>());
      },
    );

    test('a displaced approval cannot launch after confinement', () async {
      final grant = _Dispatch();
      when(() => grant.resumed).thenAnswer((_) async {});
      when(() => grant.current).thenReturn(true);
      final plan = useCaseWith().prepare(_invocation(), grant)!;
      expect(await plan.authorize(), isNull);
      when(sandboxes.confine).thenAnswer((_) async {
        when(() => grant.current).thenReturn(false);
        return const Unconfined();
      });
      expect(await (await plan.launch()).settled, isA<JobFailed>());
      verify(() => grant.resumed).called(2);
    });

    test('labels background launches only when requested', () {
      final label = bashDefinition.onRunningInBackground;
      expect(
        renderLabel(label, {'command': 'ls'}),
        'Running in the background ls',
      );
      expect(
        renderLabel(label, {'command': 'ls', 'unsandboxed': true}),
        startsWith('[unsandboxed]'),
      );
    });

    test('binds the original command to one launch', () async {
      final plan = prepare();
      final pending = plan.authorize();
      final ask = approvals.head.value! as CommandApproval;
      expect(ask.identity, _invocation().identity);
      expect(ask.command, ' ls\necho hi ');
      expect(ask.exclusiveGpu, isTrue);
      verifyNever(() => repository.prepareRecording(any()));
      approvals.answer(ask.id, allow: true);
      expect(await pending, isNull);
      final shell = liveShell();
      final job = await plan.launch();
      final request = agentRequestUsed();
      expect(request.arguments.last, ask.command);
      expect(request.sandbox, isNull);
      verifyNever(sandboxes.confine);
      shell.exiting.complete(const ProcessExited(0));
      await job.settled;
      expect(await (await plan.launch()).settled, isA<JobFailed>());
    });

    test('withdraws on stop and rejects late replies', () async {
      final plan = prepare();
      final pending = plan.authorize();
      final id = approvals.head.value!.id;
      plan.cancel();
      approvals.answer(id, allow: true);
      expect(await pending, isA<JobFailed>());
      expect(approvals.head.value, isNull);
      expect(await (await plan.launch()).settled, isA<JobFailed>());
      verifyNever(() => repository.prepareRecording(any()));
    });

    test('refuses a changed workspace after waiting', () async {
      final plan = prepare();
      final pending = plan.authorize();
      approvals.answer(approvals.head.value!.id, allow: true);
      expect(await pending, isNull);
      when(() => sandboxes.commandContext(directory)).thenReturn(null);
      expect(await (await plan.launch()).settled, isA<JobFailed>());
      verifyNever(sandboxes.confine);
    });
  });

  group('bash', () {
    /// A single-use shell whose spawn was refused, reaped the same way a real
    /// one is once it settles into its failure.
    SingleUseShell refusedShell() {
      final ending = Completer<SingleUseShellEnd>();
      final session = SingleUseShell(
        id: 'shell:0',
        host: _hostAnswering(
          () async => const TerminalSpawnFailed(
            SpawnFailure(function: 'posix_spawnp', message: 'boom'),
          ),
        ),
        request: _agentRequest,
        end: ending.future,
      );
      unawaited(
        session.settled.then((_) {
          if (ending.isCompleted) return;
          ending.complete(SingleUseShellEnd(page: stored));
        }),
      );
      when(
        () => repository.openSingleUse(
          any(),
          recording: any(named: 'recording'),
          endingChars: any(named: 'endingChars'),
        ),
      ).thenAnswer((_) async => session);
      return session;
    }

    test('replays what a finished call left on disk', () async {
      // The path outlives the session on purpose: the shell is released the
      // moment its command exits, and the file is all that is left.
      stubStored('hello');
      final shell = liveShell();
      final useCase = useCaseWith();
      final job = await useCase.respond(_invocation(), permit);
      shell.exiting.complete(const ProcessExited(0));
      await job.settled;

      final attachment = await _replayOf(useCase, 'call-1');

      expect(attachment, isA<ShellCallReplay>());
      expect(_replayText(attachment), 'hello');
      verify(
        () => repository.recordedShellFor(
          _outputPath('call-1'),
          readableBytes: any(named: 'readableBytes'),
          rows: any(named: 'rows'),
          cols: any(named: 'cols'),
          scrollbackBytes: any(named: 'scrollbackBytes'),
        ),
      ).called(1);
    });

    test('keeps every call of the conversation it is in', () async {
      // Subagents and the primary share a timeline, so a settled subagent
      // leaving the zone takes nothing away — its rows are still reachable.
      stubStored('kept');
      final first = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(agentId: 'sub-1'), permit);
      await first.session.dispose();
      final second = liveShell(id: 'shell:1');
      await useCase.respond(
        _invocation(callId: 'call-2', agentId: 'primary'),
        permit,
      );
      await second.session.dispose();

      expect(await _replayOf(useCase, 'call-1', agentId: 'sub-1'), _recorded);
      expect(await _replayOf(useCase, 'call-2', agentId: 'primary'), _recorded);
    });

    test('lets go of what it holds once the primary moves on', () async {
      stubStored('kept');
      final first = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);
      await first.session.dispose();
      expect(await _replayOf(useCase, 'call-1'), _recorded);
      expect(parses(), 1);

      revoked.add('call-1');
      expect(
        await useCase.watchShell('call-1', agentId: 'agent-1').first,
        isA<ShellCallNone>(),
      );
      await useCase.dispose();
      revoked.clear();
      final reopened = useCaseWith();

      // Nothing warm is left of it: asking again goes back to the record.
      expect(
        await reopened.watchShell('call-1', agentId: 'agent-1').first,
        isA<ShellCallReading>(),
      );
      expect(await _replayOf(reopened, 'call-1'), _recorded);
      expect(parses(), 1, reason: 'one more parse since the last count');
    });

    test('never records the shells the user drives', () {
      // They are the user's own terminal, not a call with an output to
      // answer for, so there is nothing to keep about them.
      workspace().openUserShell(rows: 24, cols: 80);

      verifyNever(
        () => repository.openSingleUse(
          any(),
          recording: any(named: 'recording'),
          endingChars: any(named: 'endingChars'),
        ),
      );
    });

    test('has nothing to replay for a call it never ran', () async {
      expect(
        await useCaseWith().watchShell('never', agentId: 'agent-1').first,
        isA<ShellCallNone>(),
      );
      verifyNever(
        () => repository.recordedShellFor(
          any(),
          readableBytes: any(named: 'readableBytes'),
          rows: any(named: 'rows'),
          cols: any(named: 'cols'),
          scrollbackBytes: any(named: 'scrollbackBytes'),
        ),
      );
    });

    test('replays an empty record for a call that printed nothing', () async {
      // Still a terminal, just an empty one — a call that ran and said
      // nothing is not the same as a call that never ran.
      stubStored('');
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);
      await shell.session.dispose();
      await _settle();

      final attachment = await _replayOf(useCase, 'call-1');

      expect(_replayText(attachment), isEmpty);
    });

    test('offers the shell vocabulary and nothing else', () {
      final definitions = useCaseWith().definitions;

      expect(definitions.definitions.map((d) => d.name), [
        bashName,
        bashReadName,
      ]);
      expect(
        definitions.definitionFor(bashName),
        same(bashDefinition),
      );
      expect(
        definitions.definitionFor(bashReadName),
        same(bashReadDefinition),
      );
    });

    test('refuses a call with no command', () async {
      final job = await useCaseWith().respond(
        _invocation(command: '   '),
        permit,
      );

      expect(job.outcome, _failed(message: contains('non-empty')));
      verifyNever(
        () => repository.openSingleUse(
          any(),
          recording: any(named: 'recording'),
          endingChars: any(named: 'endingChars'),
        ),
      );
    });

    test('runs the command it was asked to run', () async {
      final shell = liveShell();

      await useCaseWith().respond(_invocation(command: '  ls -la\n'), permit);

      expect(agentRequestUsed().arguments, ['-c', '  ls -la\n']);
      await shell.session.dispose();
    });

    test('answers with what the command printed when it exits well', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessExited(0));

      final outcome = await job.settled;
      expect(outcome, _succeeded('hello'));
      expect(outcome, _exited(const ExitedWithCode(0)));
    });

    test('records from the moment the shell opens', () async {
      // Recording starts as the shell opens, atomically — there is no window
      // in which output could arrive before the history is keeping it.
      final shell = liveShell();
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessExited(0));
      await job.settled;
      verify(
        () => repository.prepareRecording(_outputPath('call-1')),
      ).called(1);
      verify(
        () => repository.openSingleUse(
          any(),
          recording: any(named: 'recording'),
          endingChars: any(named: 'endingChars'),
        ),
      ).called(1);
    });

    test('answers from a shell whose reap tore it down', () async {
      // The history outlives the shell: the answer is made of the page the
      // reap handed back, so tearing the session down afterward changes
      // nothing.
      final shell = liveShell();
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessExited(0));
      final outcome = await job.settled;
      await shell.session.dispose();

      expect(outcome, _succeeded('hello'));
    });

    test('keeps the whole allowance for the recording to draw on', () async {
      // The answer's wording is priced where it is written, so nothing is
      // held back from the recording here.
      final shell = liveShell();
      final job = await useCaseWith().respond(
        _invocation(maxOutputChars: 5000),
        permit,
      );

      shell.exiting.complete(const ProcessExited(0));
      await job.settled;

      final endingChars =
          verify(
                () => repository.openSingleUse(
                  any(),
                  recording: any(named: 'recording'),
                  endingChars: captureAny(named: 'endingChars'),
                ),
              ).captured.single
              as int;
      expect(endingChars, 5000);
    });

    // The message and the output go into the conversation as one answer, and
    // the message is written here rather than measured anywhere else.
    test('fits the output under the message it is told with', () async {
      stubHistory(_stored('x' * 400));
      final shell = liveShell();
      final job = await useCaseWith().respond(
        _invocation(maxOutputChars: 300),
        permit,
      );

      shell.exiting.complete(const ProcessExited(2));
      final failed = await job.settled as JobFailed;

      expect(failed.content, isNotEmpty);
      expect(
        failed.message.length + '\n\n'.length + failed.content.length,
        lessThanOrEqualTo(300),
      );
    });

    test('reports a non-zero exit as a failure, output and all', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessExited(2));

      final outcome = await job.settled;
      expect(outcome, _failed(message: contains('code 2'), content: 'hello'));
      expect(outcome, _exited(const ExitedWithCode(2)));
    });

    test('reports the signal that killed the command', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessSignaled(9));

      final outcome = await job.settled;
      expect(outcome, _failed(message: contains('signal 9')));
      expect(outcome, _exited(const KilledBySignal(9)));
    });

    test('reports a shell that ended without saying how', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessSupervisorLost());

      final outcome = await job.settled;
      expect(outcome, _failed(message: contains('without reporting')));
      expect(outcome, _exited(const ExitUnreported()));
    });

    test('keeps an undecodable exit status as one it cannot report', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessUnknown());

      expect(await job.settled, _exited(const ExitUnreported()));
    });

    test('reports a refused spawn rather than waiting on it', () async {
      refusedShell();

      final job = await useCaseWith().respond(_invocation(), permit);

      final outcome = await job.settled;
      expect(
        outcome,
        _failed(message: allOf(contains('posix_spawnp'), contains('boom'))),
      );
      expect(outcome.contribution, isNull, reason: 'nothing ran');
    });

    test('settles from a session that came to rest before it looked', () async {
      final shell = liveShell();
      shell.exiting.complete(const ProcessExited(0));
      await _settle();
      expect(shell.session.state.exited, isTrue);

      final job = await useCaseWith().respond(_invocation(), permit);

      expect(await job.settled, isA<JobSucceeded>());
    });

    test('says so plainly when nothing was printed', () async {
      final shell = liveShell();
      stubHistory(_stored(''));
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessExited(0));

      expect(await job.settled, _succeeded('[no output]'));
    });

    test('says how much it left out when the output did not fit', () async {
      final shell = liveShell();
      stubHistory(
        ShellHistoryPage(
          body: Excerpt.chars('the end', start: 3993, total: 4000),
          totalLines: 300,
        ),
      );
      final job = await useCaseWith().respond(_invocation(), permit);

      shell.exiting.complete(const ProcessExited(0));

      expect(
        await job.settled,
        _succeeded(
          allOf(
            startsWith('the end'),
            contains('300 lines, 4000 chars in all'),
            contains('the last 7 chars shown'),
          ),
        ),
      );
    });

    test('refuses once as many as it may are already running', () async {
      when(
        () => repository.runningSingleUseShells,
      ).thenReturn(concurrentAgentShells);

      final job = await useCaseWith().respond(
        _invocation(callId: 'one-too-many'),
        permit,
      );

      expect(job.outcome, _failed(message: contains('as many as')));
    });

    test('runs another while there is room for one', () async {
      final shell = liveShell();

      final next = await useCaseWith().respond(
        _invocation(callId: 'call-2'),
        permit,
      );

      expect(next.outcome, isNull);
      await shell.session.dispose();
    });

    group('confinement', () {
      test('runs the command inside what the plan confines to', () async {
        final confinement = _FakeSandbox();
        when(
          () => sandboxes.confine(),
        ).thenAnswer((_) async => Confined(confinement));
        final shell = liveShell();

        await useCaseWith().respond(_invocation(), permit);

        expect(agentRequestUsed().sandbox, same(confinement));
        await shell.session.dispose();
      });

      for (final exit in [const ProcessExited(134), const ProcessSignaled(6)]) {
        test('runtime diagnostics precede write advice for $exit', () async {
          final sandbox = _MockDiagnostics();
          when(
            () => sandbox.runtimeHint(any()),
          ).thenReturn('Private process information unavailable.');
          when(
            () => sandboxes.confine(),
          ).thenAnswer((_) async => Confined(sandbox));
          stubHistory(_stored('Permission denied'));
          final shell = liveShell();
          final job = await useCaseWith().respond(_invocation(), permit);
          shell.exiting.complete(exit);
          expect(
            await job.settled,
            _failed(
              message: allOf(
                contains('Private process information unavailable.'),
                contains('unsandboxed: true'),
                isNot(contains('request_write_access')),
              ),
            ),
          );
        });
      }

      test('protected targets cannot trigger a grant suggestion', () async {
        when(
          sandboxes.confine,
        ).thenAnswer((_) async => Confined(_FakeConfinedSandbox()));
        stubHistory(_stored('touch: /work/secret/key: Permission denied'));
        final shell = liveShell();
        final job = await useCaseWith().respond(_invocation(), permit);
        shell.exiting.complete(const ProcessExited(1));
        expect(await job.settled, _failed(message: contains('protected')));
      });

      test(
        'untrusted clients get runtime advice without an escape suggestion',
        () async {
          final sandbox = _MockDiagnostics();
          when(
            () => sandbox.runtimeHint(any()),
          ).thenReturn('Unsupported runtime.');
          when(sandboxes.confine).thenAnswer((_) async => Confined(sandbox));
          final shell = liveShell();
          final job = await useCaseWith(
            allowOutside: false,
          ).respond(_invocation(), permit);
          shell.exiting.complete(const ProcessExited(1));
          expect(
            await job.settled,
            _failed(message: isNot(contains('unsandboxed'))),
          );
        },
      );

      test('points a blocked write at the write-access tool', () async {
        when(
          () => sandboxes.confine(),
        ).thenAnswer((_) async => Confined(_FakeConfinedSandbox()));
        stubHistory(
          _stored(
            'building\n'
            'mkdir: cannot create directory /srv/out: Permission denied\n',
          ),
        );
        final shell = liveShell();
        final job = await useCaseWith().respond(_invocation(), permit);

        shell.exiting.complete(const ProcessExited(1));

        expect(
          await job.settled,
          _failed(
            message: allOf(
              startsWith('Exited with code 1.'),
              contains('may have blocked a write'),
              contains('/srv/out: Permission denied'),
              contains('Writable: /work.'),
              contains('request_write_access'),
            ),
            content: contains('Permission denied'),
          ),
        );
      });

      test(
        'says nothing of the sandbox when the output blames nothing',
        () async {
          when(
            () => sandboxes.confine(),
          ).thenAnswer((_) async => Confined(_FakeConfinedSandbox()));
          stubHistory(_stored('tests failed'));
          final shell = liveShell();
          final job = await useCaseWith().respond(_invocation(), permit);

          shell.exiting.complete(const ProcessExited(1));

          expect(
            await job.settled,
            _failed(message: 'Exited with code 1.', content: 'tests failed'),
          );
        },
      );

      test('refuses the command when confinement is refused', () async {
        when(
          () => sandboxes.confine(),
        ).thenAnswer((_) async => const ConfinementRefused('no seatbelt'));

        final job = await useCaseWith().respond(_invocation(), permit);

        expect(
          job.outcome,
          _failed(message: allOf(contains('confine'), contains('no seatbelt'))),
        );
        verifyNever(
          () => repository.openSingleUse(
            any(),
            recording: any(named: 'recording'),
            endingChars: any(named: 'endingChars'),
          ),
        );
      });
    });

    test('hands the call back when the command outlives the window', () {
      fakeAsync((async) {
        final shell = liveShell();
        stubHistory(_stored('working'));
        stubStored('working');
        final useCase = useCaseWith();
        final held = <ShellCallAttachment>[];
        final watching = useCase
            .watchShell('call-1', agentId: 'agent-1')
            .listen(held.add);

        Job? job;
        String? handoff;
        unawaited(
          useCase.respond(_invocation(), permit).then((made) {
            job = made;
            unawaited(made.inBackground.then((text) => handoff = text));
          }),
        );
        async.elapse(agentShellYieldWindow + const Duration(seconds: 1));

        expect(handoff, contains('call-1'));
        expect(job!.outcome, isNull, reason: 'the command is still running');

        expect(held.last, _liveOn(shell.session));

        shell.exiting.complete(const ProcessExited(0));
        async.elapse(const Duration(seconds: 1));

        expect(job!.outcome, isA<JobSucceeded>());
        expect(held.last, _recorded, reason: 'the call let its shell go');
        unawaited(watching.cancel());
      });
    });

    test('a failed close cannot confirm shell release', () async {
      final shell = liveShell();
      when(
        () => repository.close(shell.session.id),
      ).thenThrow(StateError('transport lost'));
      final job = await useCaseWith().respond(_invocation(), permit);
      job.stop();
      expect(await job.settled, isA<JobReleaseUnknown>());
      shell.exiting.complete(const ProcessExited(1));
    });

    test('unverified teardown never reports a successful release', () async {
      final shell = liveShell(released: false);
      final job = await useCaseWith().respond(
        _invocation(exclusive: true),
        permit,
      );
      shell.exiting.complete(const ProcessExited(0));
      expect(await job.settled, isA<JobReleaseUnknown>());
    });

    test('a rejected termination leaves the GPU release unknown', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(
        _invocation(exclusive: true),
        permit,
      );
      await pumpEventQueue();
      when(shell.session.state.terminal!.kill).thenAnswer((_) async => false);
      job.stop();
      expect(await job.settled, isA<JobReleaseUnknown>());
      shell.exiting.complete(const ProcessExited(1));
    });

    test('lost supervision does not release an exclusive GPU', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(
        _invocation(exclusive: true),
        permit,
      );
      shell.exiting.complete(const ProcessSupervisorLost());
      expect(await job.settled, isA<JobReleaseUnknown>());
    });

    test(
      'cancelling an exclusive command waits for a confirmed exit',
      () async {
        final shell = liveShell();
        final job = await useCaseWith().respond(
          _invocation(exclusive: true),
          permit,
        );
        job.stop();
        await _settle();
        expect(job.outcome, isNull);
        verifyNever(() => repository.close(any()));
        shell.exiting.complete(const ProcessSignaled(9));
        expect(await job.settled, isA<JobCanceled>());
      },
    );

    test('termination failure leaves the release uncertain', () async {
      final shell = liveShell();
      final job = await useCaseWith().respond(
        _invocation(exclusive: true),
        permit,
      );
      await _settle();
      when(shell.session.state.terminal!.kill).thenThrow(StateError('lost'));
      job.stop();
      expect(await job.settled, isA<JobReleaseUnknown>());
    });

    test('keeps exclusive commands in the foreground until exit', () {
      fakeAsync((async) {
        final shell = liveShell();
        stubHistory(_stored('working'));
        String? handoff;
        JobOutcome? result;
        unawaited(
          useCaseWith().respond(_invocation(exclusive: true), permit).then((
            job,
          ) {
            unawaited(job.inBackground.then((text) => handoff = text));
            unawaited(job.settled.then((value) => result = value));
          }),
        );
        async.elapse(agentShellYieldWindow + const Duration(seconds: 1));
        expect(handoff, isNull);
        expect(result, isNull);
        shell.exiting.complete(const ProcessExited(0));
        async.flushMicrotasks();
        expect(result, isA<JobSucceeded>());
      });
    });

    test('hands a command back under the call it can be read back by', () {
      // A reader cannot ask for the session a command went to; naming the
      // call is what lets the history be read back later.
      fakeAsync((async) {
        liveShell();
        stubHistory(_stored('working'));
        String? handoff;
        unawaited(
          useCaseWith().respond(_invocation(), permit).then((job) {
            unawaited(job.inBackground.then((text) => handoff = text));
          }),
        );
        async.elapse(agentShellYieldWindow + const Duration(seconds: 1));

        expect(
          handoff,
          'Still running as call-1. You will be told how it finished.',
        );
      });
    });

    test('handing a command back does not reap it', () {
      // Reaping the shell here would lose everything the still-printing
      // command goes on to say.
      fakeAsync((async) {
        liveShell();
        unawaited(useCaseWith().respond(_invocation(), permit));
        async.elapse(agentShellYieldWindow + const Duration(seconds: 1));

        verifyNever(() => repository.close(any()));
      });
    });

    test('reports a backgrounded command without carrying its output', () {
      // The report arrives long after the allowance that measured this call,
      // so it says how much there is and carries none of it.
      stubHistory(
        ShellHistoryPage(
          body: Excerpt.chars('the end', start: 8993, total: 9000),
          totalLines: 900,
        ),
      );

      expect(
        reportOf(),
        _succeeded(
          'Exited with code 0. 900 lines, '
          '9000 chars.',
        ),
      );
    });

    test('reports how a backgrounded command failed, output still kept', () {
      final report = reportOf(exit: const ProcessExited(2));

      expect(
        report,
        _failed(
          message: contains('code 2'),
          content: allOf(contains('5 chars.'), isNot(contains('hello'))),
        ),
      );
      expect(report, _exited(const ExitedWithCode(2)));
    });

    test('reports a backgrounded command that printed nothing', () {
      stubHistory(_stored(''));

      expect(reportOf(), _succeeded('Exited with code 0. [no output]'));
    });

    test('keeps a command that finishes inside the window', () {
      fakeAsync((async) {
        final shell = liveShell();
        var handedOff = false;
        JobOutcome? outcome;

        unawaited(
          useCaseWith().respond(_invocation(), permit).then((job) {
            unawaited(job.inBackground.then((_) => handedOff = true));
            unawaited(job.settled.then((got) => outcome = got));
          }),
        );
        async.elapse(agentShellYieldWindow - const Duration(seconds: 1));

        expect(handedOff, isFalse);

        shell.exiting.complete(const ProcessExited(0));
        async.elapse(const Duration(seconds: 1));

        expect(handedOff, isFalse, reason: 'it finished inside the window');
        expect(outcome, isA<JobSucceeded>());
      });
    });

    test('stopping it keeps what was printed and releases the shell', () async {
      liveShell();
      stubHistory(_stored('half done'));

      final job = await useCaseWith().respond(_invocation(), permit);
      job.stop();

      final outcome = await job.settled;
      expect(outcome, _canceled('half done'));
      expect(outcome.contribution, isNull, reason: 'it never exited');
      verify(() => repository.close('shell:0')).called(1);
    });

    test('publishes a shell as it is taken up and released', () async {
      stubStored('hello');
      final shell = liveShell();
      final useCase = useCaseWith();
      final seen = <ShellCallAttachment>[];
      final sub = useCase
          .watchShell('call-1', agentId: 'agent-1')
          .listen(seen.add);
      await _settle();

      // Nothing held yet, so a watcher that arrives first is told so rather
      // than left waiting.
      expect(seen, [isA<ShellCallNone>()]);

      final job = await useCase.respond(_invocation(), permit);
      await _settle();
      expect(seen.last, _liveOn(shell.session));

      shell.exiting.complete(const ProcessExited(0));
      await job.settled;
      await _settle();

      // The shell going away is not the end of what there is to show: the
      // history it left takes over from it.
      expect(seen, [
        isA<ShellCallNone>(),
        _liveOn(shell.session),
        isA<ShellCallReading>(),
        isA<ShellCallReplay>(),
      ]);
      expect(_replayText(seen.last), 'hello');

      await sub.cancel();
    });

    test('tells a late watcher what the call already holds', () async {
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);

      final seen = <ShellCallAttachment>[];
      final sub = useCase
          .watchShell('call-1', agentId: 'agent-1')
          .listen(seen.add);
      await _settle();

      expect(seen, [_liveOn(shell.session)]);
      await sub.cancel();
    });

    test('knows nothing of a call that never opened a shell', () async {
      await expectLater(
        useCaseWith().watchShell('call-9', agentId: 'agent-1').first,
        completion(isA<ShellCallNone>()),
      );
    });

    test('lets go of every shell it was holding when disposed', () async {
      final useCase = useCaseWith();
      final watching = useCase.watchShell('call-1', agentId: 'agent-1');

      await useCase.dispose();

      await expectLater(
        watching,
        emitsInOrder([isA<ShellCallNone>(), emitsDone]),
      );
    });
  });

  group('warm shells', () {
    /// A parse the test completes itself, so what happens while one is in
    /// flight can be seen.
    Completer<ReplayResult> stubParsing() {
      final parsing = Completer<ReplayResult>();
      when(
        () => repository.recordedShellFor(
          any(),
          readableBytes: any(named: 'readableBytes'),
          rows: any(named: 'rows'),
          cols: any(named: 'cols'),
          scrollbackBytes: any(named: 'scrollbackBytes'),
        ),
      ).thenAnswer((_) => parsing.future);
      return parsing;
    }

    /// A call run to its end and watched through to its replay, with the
    /// watcher gone again.
    Future<ShellUseCase> replayedCall() async {
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);
      await shell.session.dispose();
      await _replayOf(useCase, 'call-1');
      await _settle();
      return useCase;
    }

    test('keeps the terminal a call ended on, never reading it back', () async {
      // Whoever is looking when the command exits sees the same screen carry
      // on, not a blank and then a copy parsed off disk.
      final replay = _surfaceOf('ended here');
      final shell = liveShell(handover: replay);
      final useCase = useCaseWith();
      final seen = <ShellCallAttachment>[];
      final sub = useCase
          .watchShell('call-1', agentId: 'agent-1')
          .listen(seen.add);
      await _settle();

      final job = await useCase.respond(_invocation(), permit);
      shell.exiting.complete(const ProcessExited(0));
      await job.settled;
      await _settle();

      expect(seen, [
        isA<ShellCallNone>(),
        _liveOn(shell.session),
        isA<ShellCallReplay>(),
      ]);
      expect((seen.last as ShellCallReplay).surface, same(replay));
      expectNoParse();
      await sub.cancel();
    });

    test('lets go of a handover from a conversation already left', () async {
      final replay = _surfaceOf('late');
      final shell = liveShell(handover: replay);
      final useCase = useCaseWith();
      final job = await useCase.respond(_invocation(), permit);
      enter('conversation-2');
      await _settle();

      shell.exiting.complete(const ProcessExited(0));
      await job.settled;
      await _settle();

      expect(await replay.changes.isEmpty, isTrue, reason: 'it was released');
    });

    test('serves a second look from memory', () async {
      stubStored('hello');
      final useCase = await replayedCall();

      final again = await useCase
          .watchShell('call-1', agentId: 'agent-1')
          .first;

      expect(again, isA<ShellCallReplay>());
      expect(parses(), 1);
    });

    test('a watcher leaving mid-parse still leaves the record warm', () async {
      final parsing = stubParsing();
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);
      await shell.session.dispose();
      final sub = useCase
          .watchShell('call-1', agentId: 'agent-1')
          .listen((_) {});
      await _settle();
      await sub.cancel();

      parsing.complete(ReplayReady(_surfaceOf('landed')));
      await _settle();

      expect(
        await useCase.watchShell('call-1', agentId: 'agent-1').first,
        isA<ShellCallReplay>(),
      );
      expect(parses(), 1);
    });

    test('says how much is on its way while it reads', () async {
      stubStored('hello');
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);
      await shell.session.dispose();

      final loading = await useCase
          .watchShell('call-1', agentId: 'agent-1')
          .first;

      expect(
        loading,
        isA<ShellCallReading>().having(
          (attachment) => attachment.bytes,
          'bytes',
          stored.body.text.length,
        ),
      );
    });

    test('discards a replay when selection changes while parsing', () async {
      final parsing = stubParsing();
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);
      await shell.session.dispose();
      final seen = <ShellCallAttachment>[];
      final sub = useCase
          .watchShell('call-1', agentId: 'agent-1')
          .listen(seen.add);
      await _settle();

      revoked.add('call-1');
      final replay = _surfaceOf('hidden');
      parsing.complete(ReplayReady(replay));
      await _settle();

      expect(seen, [isA<ShellCallReading>(), isA<ShellCallNone>()]);
      expect(await replay.changes.isEmpty, isTrue);
      await sub.cancel();
    });

    test('has nothing to show for a record that is gone', () async {
      final parsing = stubParsing();
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);
      await shell.session.dispose();
      final seen = <ShellCallAttachment>[];
      final sub = useCase
          .watchShell('call-1', agentId: 'agent-1')
          .listen(seen.add);
      await _settle();

      parsing.complete(const NoReplay());
      await _settle();

      expect(seen, [isA<ShellCallReading>(), isA<ShellCallNone>()]);
      await sub.cancel();
    });

    test('lets a replay go when none are kept', () async {
      stubStored('kept');
      final shell = liveShell();
      final useCase = useCaseWith(inspectorHistoryValue: 0);
      await useCase.respond(_invocation(), permit);
      await shell.session.dispose();
      await _replayOf(useCase, 'call-1');
      await _settle();
      expect(parses(), 1);

      expect(
        await useCase.watchShell('call-1', agentId: 'agent-1').first,
        isA<ShellCallReading>(),
      );
    });

    test("a subagent's call is warmed under its own path", () async {
      final shell = liveShell(handover: _surfaceOf('mine'));
      final useCase = useCaseWith();
      await useCase.respond(_invocation(agentId: 'sub-1'), permit);
      await shell.session.dispose();
      await _settle();

      expect(
        await useCase.watchShell('call-1', agentId: 'sub-1').first,
        isA<ShellCallReplay>(),
      );
      expect(
        await useCase.watchShell('call-1', agentId: 'agent-1').first,
        isA<ShellCallNone>(),
      );
      expectNoParse();
    });

    test('warms the newest calls of a conversation it enters', () async {
      stubStored('kept');
      enter('conversation-2', bashCalls: ['call-3', 'call-1']);
      final useCase = useCaseWith();
      await _settle();
      await _settle();

      // Oldest first, so the newest is the last to be let go of.
      expect(parsedPaths(), [
        _outputPath(
          'call-1',
          agentId: primaryAgentSessionId,
          conversationId: 'conversation-2',
        ),
        _outputPath(
          'call-3',
          agentId: primaryAgentSessionId,
          conversationId: 'conversation-2',
        ),
      ]);
      expect(
        await useCase
            .watchShell('call-3', agentId: primaryAgentSessionId)
            .first,
        isA<ShellCallReplay>(),
      );
      expect(
        await useCase
            .watchShell('call-1', agentId: primaryAgentSessionId)
            .first,
        isA<ShellCallReplay>(),
      );
    });

    test('skips what is still running', () async {
      stubStored('kept');
      final shell = liveShell();
      final useCase = useCaseWith();
      await useCase.respond(_invocation(), permit);

      expect(
        await useCase.watchShell('call-1', agentId: 'agent-1').first,
        _liveOn(shell.session),
      );
      await _settle();
      await _settle();

      expectNoParse();
      await shell.session.dispose();
    });
  });

  group('bash_read', () {
    /// What the repository answers for any page asked of it.
    void stubPage(ShellHistoryPage page) => when(
      () => repository.readHistory(
        any(),
        length: any(named: 'length'),
        at: any(named: 'at'),
        readableBytes: any(named: 'readableBytes'),
      ),
    ).thenAnswer((_) async => page);

    /// The arguments the read was actually made with.
    _ReadArgs readAs() {
      final captured = verify(
        () => repository.readHistory(
          captureAny(),
          length: captureAny(named: 'length'),
          at: captureAny(named: 'at'),
          readableBytes: any(named: 'readableBytes'),
        ),
      ).captured;
      return _ReadArgs(
        captured[0] as String,
        captured[1] as int,
        captured[2] as int,
      );
    }

    setUp(() {
      stubPage(
        ShellHistoryPage(
          body: Excerpt.chars('one\ntwo\n', total: 8),
          totalLines: 2,
        ),
      );
    });

    const producer = ToolCallIdentity(
      conversationId: 'conversation-1',
      agentId: 'agent-1',
      responseId: 'previous-response',
      callId: 'call-1',
    );

    test('a displaced page cannot answer an outstanding read', () async {
      final useCase = useCaseWith();
      final grant = _Dispatch();
      when(() => grant.resumed).thenAnswer((_) async {});
      when(() => grant.current).thenReturn(true);
      final reader = _reading(arguments: {'offset': 9});
      ToolOutput? lookup() => outputs.lookup(
        'agent-1',
        'call-1',
        reader: reader.identity,
        kind: ToolOutputKind.shell,
      );
      when(lookup).thenReturn(
        const ToolOutput(
          identity: producer,
          toolName: bashName,
          evidenceId: 'receipt',
          readableBytes: 29,
        ),
      );
      final pending = Completer<ShellHistoryPage>();
      when(
        () => repository.readHistory(
          _layout.toolOutput(producer),
          readableBytes: 29,
          length: reader.maxOutputChars,
          at: 9,
        ),
      ).thenAnswer((_) => pending.future);
      final result = useCase.respond(reader, grant);
      await _settle();
      when(lookup).thenReturn(null);
      pending.complete(
        ShellHistoryPage(
          body: Excerpt.chars('hidden', total: 6),
          totalLines: 1,
        ),
      );
      expect((await result).outcome, _failed(message: contains('No bash')));
      verify(lookup).called(2);
      verify(() => grant.resumed).called(2);
      expect(readAs().path, _layout.toolOutput(producer));
    });

    test('does not probe files after access is refused', () async {
      final reader = _reading();
      final job = await useCaseWith().respond(reader, permit);
      expect(job.outcome, _failed(message: contains('No bash')));
      verifyNever(
        () => repository.readHistory(
          any(),
          length: any(named: 'length'),
          at: any(named: 'at'),
          readableBytes: any(named: 'readableBytes'),
        ),
      );
    });

    test('answers with the lines it read and nothing else', () async {
      final useCase = await afterACall();

      final job = await useCase.respond(_reading(), permit);

      expect(job.outcome, _succeeded('one\ntwo\n'));
    });

    test('resolves the call id to where that call wrote', () async {
      // Addressed by call id, not path: the history is a binary format
      // nothing outside this can read, and the id is what a report names.
      final useCase = await afterACall();

      await useCase.respond(_reading(), permit);

      expect(readAs().path, _outputPath('call-1'));
    });

    test('refuses an id no call of this conversation answers to', () async {
      final useCase = await afterACall();

      final job = await useCase.respond(_reading(id: 'call-9'), permit);

      expect(
        job.outcome,
        _failed(message: contains('No bash call "call-9"')),
      );
      verifyNever(
        () => repository.readHistory(any(), length: any(named: 'length')),
      );
    });

    test('refuses a call with no id to read', () async {
      final job = await useCaseWith().respond(_reading(id: '   '), permit);

      expect(job.outcome, _failed(message: contains('non-empty')));
      verifyNever(
        () => repository.readHistory(any(), length: any(named: 'length')),
      );
    });

    test('never opens a shell to answer one', () async {
      final useCase = await afterACall();
      clearInteractions(repository);

      await useCase.respond(_reading(), permit);

      verifyNever(() => repository.open(any()));
    });

    test('starts where it was asked to', () async {
      final useCase = await afterACall();

      await useCase.respond(_reading(arguments: {'offset': 40}), permit);

      expect(readAs().at, 40);
    });

    test(
      'starts at the beginning when asked for no page in particular',
      () async {
        final useCase = await afterACall();

        await useCase.respond(_reading(), permit);

        expect(readAs().at, 0);
      },
    );

    test('takes a place the model wrote as text', () async {
      // Models routinely answer an integer parameter with "40".
      final useCase = await afterACall();

      await useCase.respond(_reading(arguments: {'offset': '40'}), permit);

      expect(readAs().at, 40);
    });

    test('takes a place that arrived as a whole double', () async {
      final useCase = await afterACall();

      await useCase.respond(_reading(arguments: {'offset': 40.0}), permit);

      expect(readAs().at, 40);
    });

    test(
      'reads from the beginning rather than refusing a bad offset',
      () async {
        // Nothing about "banana" says which page was wanted, and the first one
        // is a better answer than a failure the model has to recover from.
        final useCase = await afterACall();

        await useCase.respond(
          _reading(arguments: {'offset': 'banana'}),
          permit,
        );

        expect(readAs().at, 0);
      },
    );

    test('asks for the whole allowance and fits the page to it', () async {
      final useCase = await afterACall();

      await useCase.respond(_reading(maxOutputChars: 5000), permit);

      expect(readAs().length, 5000);
    });

    test('says how much it showed and where to carry on from', () async {
      // A page stops wherever the allowance ran out, which the reader had no
      // way of knowing in advance, so what came back is worth saying outright.
      stubPage(
        ShellHistoryPage(
          body: Excerpt.chars('first page', total: 300),
          totalLines: 30,
        ),
      );
      final useCase = await afterACall();

      final job = await useCase.respond(_reading(), permit);

      expect(
        job.outcome,
        _succeeded(
          allOf(
            startsWith('first page'),
            contains('chars 0 to 10 of 300'),
            contains('290 to go'),
            contains('bash_read(id: "call-1", offset: 10)'),
          ),
        ),
      );
    });

    test('leaves the last page to speak for itself', () async {
      stubPage(
        ShellHistoryPage(
          body: Excerpt.chars('the end', start: 293, total: 300),
          totalLines: 30,
        ),
      );
      final useCase = await afterACall();

      final job = await useCase.respond(_reading(), permit);

      expect(job.outcome, _succeeded('the end'));
    });

    test('says plainly that the command printed nothing', () async {
      stubPage(
        ShellHistoryPage.empty(at: 0, totalChars: 0, totalLines: 0),
      );
      final useCase = await afterACall();

      final job = await useCase.respond(_reading(), permit);

      expect(job.outcome, _succeeded('[no output]'));
    });

    test('says how far the record goes when asked past its end', () async {
      // Told the extent, the model can ask again for somewhere that exists
      // instead of reading an empty answer as "the output is gone".
      stubPage(
        ShellHistoryPage.empty(at: 900, totalChars: 300, totalLines: 30),
      );

      final useCase = await afterACall();

      final job = await useCase.respond(
        _reading(arguments: {'offset': 900}),
        permit,
      );

      expect(
        job.outcome,
        _succeeded(
          allOf(contains('nothing at 900'), contains('300 chars in all')),
        ),
      );
    });
  });
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

_MockTerminalHost _hostAnswering(
  Future<TerminalSpawnResult> Function() answer,
) {
  final host = _MockTerminalHost();
  when(
    () => host.spawn(
      superviseTree: true,
      workingDirectory: any(named: 'workingDirectory'),
      executable: any(named: 'executable'),
      arguments: any(named: 'arguments'),
      environment: any(named: 'environment'),
      launchMode: any(named: 'launchMode'),
      rows: any(named: 'rows'),
      cols: any(named: 'cols'),
      scrollbackBytes: any(named: 'scrollbackBytes'),
      forwardHostResize: any(named: 'forwardHostResize'),
      sandbox: any(named: 'sandbox'),
    ),
  ).thenAnswer((_) => answer());
  return host;
}

final _agentRequest = ShellSessionRequest.agentShell(
  command: 'ls',
  rows: 24,
  cols: 120,
  scrollbackBytes: 4096,
  environment: const ShellEnvironment(
    workingDirectory: '/home/cow',
    userland: ShellUserland(
      binDir: '/opt/bestie/bin',
      shellPath: '/opt/bestie/bin/brush',
      executables: ShellExecutables.posix,
    ),
    hostEnvironment: {},
    homeDir: '/home/cow',
  ),
);

ToolCallInvocation _invocation({
  Map<String, Object?> options = const {},
  bool exclusive = false,
  String command = 'ls',
  String callId = 'call-1',
  String agentId = 'agent-1',
  String conversationId = 'conversation-1',
  String? outputPath,
  int maxOutputChars = 4000,
}) => ToolCallInvocation(
  identity: ToolCallIdentity(
    conversationId: conversationId,
    agentId: agentId,
    responseId: 'r',
    callId: callId,
  ),
  toolName: bashName,
  outputPath:
      outputPath ??
      _outputPath(callId, agentId: agentId, conversationId: conversationId),
  maxOutputChars: maxOutputChars,
  arguments: <String, Object?>{
    ...options,
    'command': command,
    if (exclusive) 'gpu': 'exclusive',
  },
);

ToolCallInvocation _reading({
  String id = 'call-1',
  Map<String, Object?> arguments = const {},
  int maxOutputChars = 4000,
}) => ToolCallInvocation(
  identity: const ToolCallIdentity(
    conversationId: 'conversation-1',
    agentId: 'agent-1',
    responseId: 'r',
    callId: 'call-2',
  ),
  toolName: bashReadName,
  outputPath: _outputPath('call-2'),
  maxOutputChars: maxOutputChars,
  arguments: <String, Object?>{'id': id, ...arguments},
);

/// A success whose content matches [content].
Matcher _succeeded(Object content) => isA<JobSucceeded>().having(
  (outcome) => outcome.content,
  'content',
  content,
);

/// An outcome that kept how its process ended, and only that, for the user.
Matcher _exited(ExitStatus status) => isA<JobOutcome>().having(
  (outcome) => outcome.contribution,
  'contribution',
  ExitContribution(status: status),
);

/// A failure whose message and content match what they were given.
Matcher _failed({Object? message, Object? content}) {
  var matcher = isA<JobFailed>();
  if (message != null) {
    matcher = matcher.having((outcome) => outcome.message, 'message', message);
  }
  if (content != null) {
    matcher = matcher.having((outcome) => outcome.content, 'content', content);
  }
  return matcher;
}

/// A deliberate stop holding [content].
Matcher _canceled(Object content) =>
    isA<JobCanceled>().having((outcome) => outcome.content, 'content', content);

/// The whole of a recording holding [text], which is what a command whose
/// output fitted its allowance ends with.
ShellHistoryPage _stored(String text) => ShellHistoryPage(
  body: Excerpt.chars(text, total: text.length),
  totalLines: text.isEmpty ? 0 : text.split('\n').length,
);

/// A recorded history, parsed and ready to draw.
final Matcher _recorded = isA<ShellCallReplay>();

/// A real recorded surface holding [ansi], parsed on the spot — the mock hands
/// this back in place of the off-isolate parse the domain would do.
RecordedShell _surfaceOf(String ansi) {
  final bytes = Uint8List.fromList(utf8.encode(ansi));
  final lines = ansi.isEmpty ? 0 : ansi.split('\r\n').length;
  return RecordedShell(
    screen: Screen.fromAnsi(
      bytes,
      rows: 24,
      cols: 80,
      scrollbackBytes: 1 << 20,
    ),
    totalLines: lines,
    totalChars: ansi.length,
    clippedAtStart: false,
  );
}

/// The replay a settled call ends on, past any [ShellCallReading] it opens
/// the read with.
Future<ShellCallAttachment> _replayOf(
  ShellUseCase useCase,
  String callId, {
  String agentId = 'agent-1',
}) => useCase
    .watchShell(callId, agentId: agentId)
    .firstWhere((attachment) => attachment is ShellCallReplay);

/// The visible text of a replay's screen, trimmed of the blank grid around it.
String _replayText(ShellCallAttachment attachment) =>
    (attachment as ShellCallReplay).surface.screen!.snapshot().text.trim();

/// The live shell [session], and that one specifically.
Matcher _liveOn(TerminalSurface session) =>
    isA<ShellCallLive>().having((a) => a.session, 'session', same(session));
