import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:process_host/process_host.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/src/shell_call_attachment.dart';
import 'package:shell_use_case/src/shell_call_index.dart';
import 'package:shell_use_case/src/shell_config_keys.dart';
import 'package:shell_use_case/src/shell_replies.dart';
import 'package:shell_use_case/src/shell_tools.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// How long a command is given to finish before it is handed back as
/// something to watch rather than something to wait for.
const Duration agentShellYieldWindow = Duration(seconds: 10);

/// Agent shells that may run at once.
const int concurrentAgentShells = 8;

/// The terminal an agent's command is given before anything resizes it.
const int _agentShellRows = 24;
const int _agentShellCols = 40;

/// Opens and closes the shell sessions bestie runs, and answers the shell tools
/// an agent calls.
@useCase
class ShellUseCase implements PreparingResponder, CommandContribution {
  ShellUseCase({
    required this.repository,
    required this.environment,
    required this.config,
    required this.configKeys,
    required this.sandboxes,
    required this.approvals,
    required this.allowUnsandboxedRequests,
    required this.primary,
    required this.layout,
  }) {
    _calls = ShellCallIndex(
      repository: repository,
      primary: primary,
      layout: layout,
      config: config,
      configKeys: configKeys,
    );
    commands = List.unmodifiable([
      Command(
        id: 'shell.closeTerminal',
        title: 'Close terminal session',
        glyph: '⊠',
        description: 'End the embedded shell and free its pane',
        group: 'Terminal',
        availability: _closeTerminalAvailability(),
        body: CommandFlow(
          next: _closeTerminalFlow,
          invoke: _closeTerminalInvoke,
        ),
      ),
    ]);
  }

  @override
  late final List<Command> commands;

  static const _closeTerminalKey = ParamKey<String>('shellSessionId');

  /// Tracks every session this opens.
  final ShellRepository repository;

  /// The environment every session runs in.
  final ShellEnvironment environment;

  /// Resolves shell configuration.
  final ConfigKeyResolver config;

  final ShellConfigKeys configKeys;

  /// Provisions the confinement each agent command runs under.
  final SandboxRepository sandboxes;
  final ApprovalRepository approvals;
  final bool allowUnsandboxedRequests;

  /// The session whose conversation's shell calls stay warm.
  final AgentSession primary;

  /// Where each call's record lives.
  final ConversationLayout layout;

  /// Which agent call each shell belongs to, and the record each leaves.
  late final ShellCallIndex _calls;

  int get _scrollbackBytes => configKeys.scrollbackBytes(config);

  /// Snapshot of the shells the user drives, in the order they were opened.
  List<ShellSessionSummary> get userShells => _onlyUser(repository.sessions);

  /// Emits [userShells] each time the roster changes.
  Stream<List<ShellSessionSummary>> get userShellsStream =>
      repository.sessionsStream.map(_onlyUser);

  /// The live session registered under [id], or null once it has been closed.
  ShellSession? sessionFor(ShellSessionId id) => repository.sessionFor(id);

  /// What the call [toolCallId] of [agentId] has to show of its shell as it
  /// runs, ends, and is read back.
  Stream<ShellCallAttachment> watchShell(
    String toolCallId, {
    required String agentId,
  }) => _calls.watch(toolCallId, agentId: agentId);

  List<ShellSessionSummary> _onlyUser(List<ShellSessionSummary> sessions) => [
    for (final session in sessions)
      if (session.kind == ShellSessionKind.interactive) session,
  ];

  /// Opens a shell the user drives.
  ShellSession openUserShell({required int rows, required int cols}) =>
      repository.open(
        ShellSessionRequest.userShell(
          environment: environment,
          rows: rows,
          cols: cols,
          scrollbackBytes: _scrollbackBytes,
        ),
      );

  /// Closes the session registered under [id].
  Future<void> close(ShellSessionId id) => repository.close(id);

  // ── Palette commands ──────────────────────────────────

  Stream<Availability> _closeTerminalAvailability() => gatedAvailability(
    () => userShells,
    userShellsStream,
    (sessions) => sessions.isEmpty
        ? const Unavailable('no open terminal')
        : const Available(),
  );

  Param? _closeTerminalFlow(Answers soFar) =>
      soFar.maybe(_closeTerminalKey) == null
      ? ChoiceParam<String>.fixed(
          key: _closeTerminalKey,
          label: 'Terminal',
          options: [
            for (final session in userShells)
              Option(value: session.id, label: session.title),
          ],
        )
      : null;

  Future<CommandResult> _closeTerminalInvoke(Answers answers) async {
    final id = answers.get(_closeTerminalKey);
    if (sessionFor(id) == null) {
      return const CommandRejected('terminal already closed');
    }
    await close(id);
    return const CommandRan();
  }

  // ── Tool surface ──────────────────────────────────────

  @override
  ToolDefinitions get definitions => shellToolDefinitions;

  @override
  bool requiresGpu(ToolCallInvocation invocation) =>
      invocation.toolName == bashName &&
      invocation.arguments['gpu'] == 'exclusive';

  @override
  PreparedInvocation? prepare(ToolCallInvocation invocation) =>
      invocation.toolName == bashName ? _ShellLaunch(this, invocation) : null;

  @override
  Future<Job> respond(ToolCallInvocation invocation) async {
    if (invocation.toolName == bashReadName) return _readBack(invocation);
    final plan = _ShellLaunch(this, invocation);
    final error = await plan.authorize();
    return error == null ? plan.launch() : Job.failed(error.message);
  }

  /// Answers a `bash_read` call with a page of what a command printed.
  Future<Job> _readBack(ToolCallInvocation invocation) async {
    final id = (invocation.arguments['id'] as String?)?.trim() ?? '';
    if (id.isEmpty) {
      return Job.failed('$bashReadName requires a non-empty "id".');
    }
    final path = layout.toolOutput(
      conversationId: invocation.conversationId,
      agentId: invocation.agentId,
      callId: id,
    );
    if (await repository.historyExtent(path) == null) {
      return Job.failed('No $bashName call "$id" here.');
    }

    final page = await repository.readHistory(
      path,
      length: invocation.maxOutputChars,
      at: _whole(invocation.arguments['offset']) ?? 0,
    );
    return Job.done(page.read(id, maxChars: invocation.maxOutputChars));
  }

  /// A tool argument as a place in the output, or null when it was not one.
  static int? _whole(Object? argument) => switch (argument) {
    final int value => value,
    final String value => int.tryParse(value),
    final num value => value.toInt(),
    _ => null,
  };

  Future<Job> _run(_ShellLaunch plan) async {
    final invocation = plan.invocation;
    if (plan.cancelled) return Job.failed('Launch cancelled.');
    if (repository.runningSingleUseShells >= concurrentAgentShells) {
      return Job.failed(
        'Already running $concurrentAgentShells shells, which is as many as '
        'are allowed at once. Wait for one to finish.',
      );
    }

    final recording = await repository.prepareRecording(invocation.outputPath);
    if (plan.cancelled) {
      await recording.close();
      return Job.failed('Launch cancelled.');
    }
    final context = plan.context;
    final decision = context == null
        ? await sandboxes.confine()
        : context.matches(
            sandboxes.commandContext(plan.request.workingDirectory),
          )
        ? const Unconfined()
        : const ConfinementRefused('The approved launch context changed.');
    if (plan.cancelled ||
        repository.runningSingleUseShells >= concurrentAgentShells) {
      await recording.close();
      return Job.failed(
        plan.cancelled ? 'Launch cancelled.' : 'No free shell slot.',
      );
    }
    if (decision is ConfinementRefused) {
      await recording.close();
      return Job.failed('Could not confine the shell: ${decision.reason}');
    }
    final confinement = decision is Confined ? decision.sandbox : null;

    // The repository records from open and reaps on settle, so the record is
    // complete once the shell is gone.
    final session = await repository.openSingleUse(
      plan.request.confinedBy(confinement),
      recording: recording,
      endingChars: invocation.maxOutputChars,
    );
    _calls.attach(invocation, session);

    final job = _ShellJob();
    unawaited(_drive(job, session, invocation, confinement));
    return job;
  }

  Future<void> dispose() => _calls.dispose();

  /// Runs [job] to its outcome, knowing what [confinement] it ran under.
  Future<void> _drive(
    _ShellJob job,
    SingleUseShell session,
    ToolCallInvocation invocation,
    Sandbox? confinement,
  ) async {
    final ended = Future.any<Object?>([
      session.historyPage,
      job.stopRequested,
    ]);

    // Once handed back, whatever it settles to is a report, not its answer.
    var reply = ShellReply.answer;
    final exclusive = requiresGpu(invocation);
    if (exclusive) {
      await ended;
      if (job.wasStopped) {
        try {
          if (!await session.terminate()) {
            job.complete(const JobReleaseUnknown('Shell termination failed.'));
            return;
          }
        } on Object catch (error) {
          job.complete(JobReleaseUnknown('Could not stop shell: $error'));
          return;
        }
      }
    } else if (await _outlived(ended)) {
      final outside = invocation.arguments['unsandboxed'] == true;
      job.goToBackground(
        '${outside ? "Outside sandbox. " : ""}'
        'Still running as ${invocation.callId}. You will be told how it '
        'finished.',
      );
      reply = ShellReply.report;
      await ended;
    }

    if (job.wasStopped && !exclusive) await repository.close(session.id);
    final end = await session.ended;
    if (!end.released) {
      job.complete(
        const JobReleaseUnknown('Shell cleanup could not be confirmed.'),
      );
      return;
    }
    final stored = end.page;
    final state = exclusive || !job.wasStopped ? await session.settled : null;
    if (exclusive &&
        state?.failure == null &&
        (state?.exitStatus).asExitStatus is ExitUnreported) {
      job.complete(
        const JobReleaseUnknown('Shell exit could not be confirmed.'),
      );
      return;
    }
    final outcome = _outcomeFor(
      job.wasStopped ? null : state,
      stored,
      reply,
      invocation,
      confinement,
    );
    job.complete(outcome);
  }

  /// Whether [ended] was still outstanding when the yield window closed.
  Future<bool> _outlived(Future<Object?> ended) async {
    const pending = Object();
    return identical(
      await ended.timeout(agentShellYieldWindow, onTimeout: () => pending),
      pending,
    );
  }

  /// The outcome [state] came to under [confinement], carrying [stored] told
  /// as [reply] within what [invocation] allowed its answer.
  JobOutcome _outcomeFor(
    ShellSessionState? state,
    ShellHistoryPage stored,
    ShellReply reply,
    ToolCallInvocation invocation,
    Sandbox? confinement,
  ) {
    final failure = state?.failure;
    if (state == null) {
      const message = 'The shell was closed before the command finished.';
      return JobCanceled(
        message,
        content: _under(message, stored, reply, invocation),
      );
    }
    if (failure != null) {
      return JobFailed(
        'Could not start a shell: ${failure.function}: ${failure.message}',
      );
    }

    final exit = state.exitStatus;
    final contribution = ExitContribution(status: exit.asExitStatus);
    final message = switch (exit) {
      ProcessExited(code: 0) => null,
      ProcessExited(:final code) =>
        'Exited with code $code.'
            '${_sandboxHint(exit, confinement, stored)}',
      ProcessSignaled(:final signal) =>
        'Killed by signal $signal.'
            '${_sandboxHint(exit, confinement, stored)}',
      ProcessUnknown() ||
      ProcessSupervisorLost() ||
      null => 'The shell ended without reporting how.',
    };

    // Alone among these, a success has no words of its own for a report to
    // carry, so how it exited is the body's to say.
    if (message == null) {
      return JobSucceeded(
        stored.told(
          reply,
          id: invocation.callId,
          maxChars: invocation.maxOutputChars,
          lead: 'Exited with code 0.',
        ),
        contribution: contribution,
      );
    }
    return JobFailed(
      message,
      content: _under(message, stored, reply, invocation),
      contribution: contribution,
    );
  }

  /// What the sandbox may have had to do with [exit], read from what the
  /// command printed under [confinement].
  String _sandboxHint(
    ProcessExit exit,
    Sandbox? confinement,
    ShellHistoryPage stored,
  ) {
    if (confinement is! ConfinedSandbox) return '';
    final diagnosis = const SandboxSuspector().diagnose(
      exit: exit,
      sandbox: confinement,
      output: stored.body.text,
    );
    if (diagnosis == null) return '';
    final evidence = diagnosis.evidence.trim();
    if (diagnosis.cause == SandboxCause.runtime) {
      return allowUnsandboxedRequests
          ? ' $evidence If a scoped grant cannot help, request one launch '
                'with unsandboxed: true and a reason.'
          : ' $evidence';
    }
    final enforcement = confinement.enforcement;
    if (enforcement.deniedReads.any(
      (path) => path.isNotEmpty && evidence.contains(path),
    )) {
      return ' This path is protected. Additional grants cannot cover it.';
    }
    return switch (diagnosis.cause) {
      SandboxCause.runtime => ' $evidence',
      SandboxCause.read =>
        ' The sandbox may have blocked a read: $evidence '
            'If needed, use request_read_access for the narrowest target.',
      SandboxCause.ambiguous =>
        ' Permission denied. Check the operation and '
            'target before requesting additional access.',
      SandboxCause.network =>
        ' Network access is restricted in this sandbox. '
            'Check the destination and network policy.',
      SandboxCause.write =>
        ' The sandbox may have blocked a write: $evidence '
            'Writable: ${enforcement.writableRoots.join(', ')}. '
            'If needed, call request_write_access for the narrowest directory.',
    };
  }

  /// What the command printed, told as [reply] to go under [message].
  String _under(
    String message,
    ShellHistoryPage stored,
    ShellReply reply,
    ToolCallInvocation invocation,
  ) => stored.told(
    reply,
    id: invocation.callId,
    maxChars: roomUnderMessage(message, maxChars: invocation.maxOutputChars),
  );
}

@PartOf(ShellUseCase)
final class _ShellLaunch implements PreparedInvocation {
  _ShellLaunch(this.owner, this.invocation);
  final ShellUseCase owner;
  final ToolCallInvocation invocation;
  late final ShellSessionRequest request;
  _LaunchPhase phase = _LaunchPhase.created;
  CommandContext? context;
  String? pendingId;
  bool get cancelled => phase == _LaunchPhase.cancelled;

  @override
  Future<JobFailed?> authorize() async {
    if (phase != _LaunchPhase.created) {
      return const JobFailed('Invalid launch.');
    }
    phase = _LaunchPhase.authorizing;
    final command = invocation.arguments['command'];
    if (command is! String ||
        command.trim().isEmpty ||
        command.contains('\x00')) {
      return const JobFailed('$bashName requires a non-empty "command".');
    }
    request = ShellSessionRequest.agentShell(
      environment: owner.environment,
      command: command,
      rows: _agentShellRows,
      cols: _agentShellCols,
      scrollbackBytes: owner._scrollbackBytes,
    );
    final arguments = invocation.arguments;
    final outside = arguments['unsandboxed'];
    if (arguments.containsKey('unsandboxed') && outside is! bool) {
      return const JobFailed('unsandboxed must be a boolean.');
    }
    if (outside == true) {
      if (!owner.allowUnsandboxedRequests) {
        return const JobFailed('Command approval is unavailable.');
      }
      final reason = arguments['reason'];
      if (reason is! String || reason.trim().isEmpty) {
        return const JobFailed('Provide a reason to run outside the sandbox.');
      }
      final snapshot = owner.sandboxes.commandContext(request.workingDirectory);
      if (snapshot == null) {
        return const JobFailed(
          'A ready sandbox and verified workspace are required.',
        );
      }
      final queue = owner.approvals;
      final id = pendingId = queue.nextId();
      final answer = await queue.enqueue(
        CommandApproval(
          id: id,
          command: command,
          directory: snapshot.directory.path,
          agentId: invocation.agentId,
          callId: invocation.callId,
          reason: reason,
          exclusiveGpu: owner.requiresGpu(invocation),
        ),
      );
      pendingId = null;
      if (cancelled || answer != ApprovalAnswer.allowed) {
        return JobFailed(switch (answer) {
          ApprovalAnswer.declined => 'The user denied this command.',
          ApprovalAnswer.unavailable => 'Command approval is unavailable.',
          _ => 'Command approval cancelled.',
        });
      }
      context = snapshot;
    }
    phase = _LaunchPhase.authorized;
    return null;
  }

  @override
  void cancel() {
    phase = _LaunchPhase.cancelled;
    if (pendingId case final id?) owner.approvals.withdraw(id);
  }

  @override
  Future<Job> launch() async {
    if (phase != _LaunchPhase.authorized) {
      return Job.failed('Launch not authorized.');
    }
    phase = _LaunchPhase.consumed;
    return owner._run(this);
  }
}

enum _LaunchPhase { created, authorizing, authorized, consumed, cancelled }

/// A [Job] whose work is a shell session.
final class _ShellJob implements Job {
  final _settled = Completer<JobOutcome>();
  final _inBackground = Completer<String>();
  final _stopRequested = Completer<void>();
  JobOutcome? _outcome;

  @override
  JobOutcome? get outcome => _outcome;

  @override
  Future<JobOutcome> get settled => _settled.future;

  @override
  Future<String> get inBackground => _inBackground.future;

  /// Completes when someone asks this job to stop.
  Future<void> get stopRequested => _stopRequested.future;

  bool get wasStopped => _stopRequested.isCompleted;

  void goToBackground(String content) => _inBackground.complete(content);

  void complete(JobOutcome outcome) {
    if (_settled.isCompleted) return;
    _outcome = outcome;
    _settled.complete(outcome);
  }

  @override
  void stop() {
    if (!_stopRequested.isCompleted) _stopRequested.complete();
  }
}
