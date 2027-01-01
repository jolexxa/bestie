import 'dart:async';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/src/filesystem_access_job.dart';
import 'package:sandbox_use_case/src/filesystem_access_outcome.dart';
import 'package:sandbox_use_case/src/grants_forgotten.dart';
import 'package:sandbox_use_case/src/sandbox_config_keys.dart';
import 'package:sandbox_use_case/src/sandbox_setup_action.dart';
import 'package:sandbox_use_case/src/sandbox_tools.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Plans the session's confinement: the one [SandboxPlan] every feature that
/// runs the agent's programs composes over, widened as the user allows the
/// agent's programs to write beyond the workspace.
@useCase
class SandboxUseCase implements CommandContribution, ToolResponder {
  SandboxUseCase({
    required this.sandboxes,
    required ApprovalRepository approvals,
    required this.config,
    required this.configKeys,
    required this.sandboxModel,
    this.grantScope = GrantScope.persistent,
  }) : _queue = approvals;

  /// Provisions and reuses this session's confinement.
  final SandboxRepository sandboxes;

  /// Resolves the sandbox configuration and keeps the user's write grants.
  final ConfigRepository config;

  /// The keys the sandbox toggles live under.
  final SandboxConfigKeys configKeys;

  /// The platform-shaped policy — which system trees and home paths a confined
  /// program may read, and which temp trees it may write. Selected by OS at
  /// the composition root.
  final SandboxPlatformModel sandboxModel;
  final GrantScope grantScope;

  /// The palette registers once and follows each command's availability.
  @override
  late final List<Command> commands = [
    for (final action in SandboxSetupAction.values) _setupCommand(action),
    if (sandboxModel == SandboxPlatformModel.windows) _addParents,
    _resetCommand,
    for (final mode in AccessMode.values) _forgetCommand(mode),
  ];

  @override
  ToolDefinitions get definitions => sandboxToolDefinitions;

  final ApprovalRepository _queue;
  final StreamController<GrantsForgotten> _forgotten =
      StreamController<GrantsForgotten>.broadcast();
  StreamSubscription<ConfigChange>? _configSub;
  late OSPlatform _platform;
  late String _workspace;
  late List<String> _programRoots;

  /// Where the session's sandbox stands since startup, as it moves.
  ValueStream<SandboxReadiness> get readiness => sandboxes.readiness;

  /// The ask in front of the user, or null when there is none, as it moves.
  ValueStream<ApprovalRequest?> get pendingApproval => _queue.head;

  /// Each time the user takes back their grants, once the sandbox has
  /// been rebuilt without them.
  Stream<GrantsForgotten> get grantsForgotten => _forgotten.stream;

  /// Plans confinement for a session on [platform]: working in its working
  /// directory, as the user whose home it names, with programs staging files
  /// in its temp directory, where the agent's programs live under
  /// [programRoots]. Provisioning starts at once on a prepared host;
  /// otherwise it waits for permission.
  SandboxPlan setupSandbox({
    required OSPlatform platform,
    required List<String> programRoots,
    String? workingDirectory,
  }) {
    _platform = platform;
    _workspace = workingDirectory ?? platform.workingDirectory;
    _programRoots = List.unmodifiable(programRoots);
    _configSub ??= config.immediateChanges
        .where(configKeys.affectedBy)
        .listen((_) => _refresh());
    return _refresh();
  }

  SandboxPlan _refresh() {
    _queue.withdrawCommands();
    if (!config.resolve(configKeys.sandboxAgentShell.global)) {
      _queue.withdrawAll();
      return sandboxes.configure(null);
    }
    return sandboxes.configure(
      SandboxPolicy(
        platform: _platform,
        model: sandboxModel,
        workspace: _workspace,
        programRoots: _programRoots,
        saved: _grants,
        reads: _reads,
        network: config.resolve(configKeys.sandboxNetworkTier.global),
        scope: grantScope,
      ),
    );
  }

  /// Waits for startup to finish or require a decision, without initiating
  /// any interactive host preparation.
  Future<SandboxSettled> get startup =>
      readiness.whereType<SandboxSettled>().first;

  /// Setup continues in the background. Readiness reports the outcome.
  void answerSetup(SandboxSetupAction action) {
    _queue.withdrawCommands();
    switch (action) {
      case SandboxSetupAction.initialize:
        unawaited(sandboxes.initialize());
      case SandboxSetupAction.initializeWithParentAccess:
        unawaited(sandboxes.initialize(SandboxSetup.withParentAccess));
      case SandboxSetupAction.skip:
        sandboxes.skipInitialization();
    }
  }

  /// Reverses every grant and starts over.
  Future<PolicyChange> reset() {
    _queue.withdrawCommands();
    return sandboxes.reset();
  }

  /// The user's answer to the ask [id]; ignored for an ask no longer waiting.
  void withdrawApproval(String id) => _queue.withdraw(id);
  void approvalUnavailable(String id) => _queue.unavailable(id);
  void answerApproval(String id, {required bool allow}) {
    final request = _queue.answer(id, allow: allow);
    if (!allow && request is FilesystemApproval) {
      sandboxes.decline(request.mode, request.path);
    }
  }

  @override
  Future<Job> respond(ToolCallInvocation invocation) async {
    final tool = invocation.toolName;
    final mode = switch (tool) {
      requestReadAccessName => AccessMode.read,
      requestWriteAccessName => AccessMode.write,
      _ => null,
    };
    if (mode == null) return Job.failed('Unknown access request.');
    final path = invocation.arguments['path'];
    final reason = invocation.arguments['reason'];
    if (path is! String || path.trim().isEmpty) {
      return Job.failed('$tool requires a non-empty "path".');
    }
    if (reason is! String || reason.trim().isEmpty) {
      return Job.failed('$tool requires a non-empty "reason".');
    }
    final job = FilesystemAccessJob(_queue, _queue.nextId());
    unawaited(
      _requestAccess(
        job.id,
        invocation,
        path,
        reason,
        mode,
      ).then((outcome) => job.complete(_told(outcome, mode))),
    );
    return job;
  }

  Future<void> dispose() async {
    _queue.withdrawAll();
    await _configSub?.cancel();
    await _forgotten.close();
  }

  List<ReadGrant> get _reads =>
      config.resolve(configKeys.sandboxReadGrants.global);

  List<String> get _grants =>
      config.resolve(configKeys.sandboxWriteGrants.global);

  Future<FilesystemAccessOutcome> _requestAccess(
    String id,
    ToolCallInvocation invocation,
    String raw,
    String reason,
    AccessMode mode,
  ) async {
    final evaluation = sandboxes.evaluate(raw, mode: mode);
    switch (evaluation) {
      case AlreadyAllowed(:final path):
        return FilesystemAccessAlreadyAllowed(path);
      case AccessDenied(:final path, :final reason):
        return FilesystemAccessRefused(path, reason);
      case NeedsConsent(:final target, :final shownPath):
        final request = FilesystemApproval(
          id: id,
          identity: invocation.identity,
          reason: reason,
          scope: grantScope,
          mode: mode,
          kind: target.kind,
          path: target.path,
          shownPath: shownPath,
          create: target.needsCreation,
        );
        final dispatch = invocation.dispatch;
        switch (await _queue.enqueue(request, dispatch: dispatch)) {
          case ApprovalAnswer.declined:
            return FilesystemAccessDeclined(target.path);
          case ApprovalAnswer.unavailable:
            return FilesystemAccessFailed(target.path, 'Approval unavailable.');
          case ApprovalAnswer.withdrawn:
            return FilesystemAccessWithdrawn(target.path);
          case ApprovalAnswer.allowed:
            try {
              return await _grant(id, evaluation, dispatch);
            } finally {
              _queue.withdraw(id);
            }
        }
    }
  }

  Future<FilesystemAccessOutcome> _grant(
    String id,
    NeedsConsent request,
    ToolDispatch? dispatch,
  ) async {
    final path = request.target.path;
    final withdrawal = _queue.withdrawal(id);
    if (withdrawal == null) return FilesystemAccessWithdrawn(path);
    if (dispatch != null) await Future.any([dispatch.resumed, withdrawal]);
    if (_queue.withdrawal(id) == null || dispatch?.current == false) {
      return FilesystemAccessWithdrawn(path);
    }
    final prepared = await sandboxes.prepareGrant(request);
    final PolicyChange outcome;
    if (prepared is GrantCandidate) {
      PolicyChange result;
      try {
        if (dispatch != null) await Future.any([dispatch.resumed, withdrawal]);
        if (_queue.withdrawal(id) == null || dispatch?.current == false) {
          await sandboxes.finishGrant(
            prepared,
            const PolicyRejected('Approval withdrawn.'),
          );
          return FilesystemAccessWithdrawn(path);
        }
        result =
            sandboxes.validateGrant(prepared) ??
            (grantScope == GrantScope.session
                ? const PolicyApplied()
                : _persist(path, request.mode, prepared.target.kind));
      } on Object catch (error) {
        result = PublicationUnknown(
          'Policy publication could not be confirmed: $error',
        );
      }
      outcome = await sandboxes.finishGrant(prepared, result);
    } else {
      outcome = prepared as PolicyChange;
    }
    return switch (outcome) {
      PolicyApplied() => FilesystemAccessGranted(path),
      PolicyRejected(:final reason) => FilesystemAccessFailed(path, reason),
    };
  }

  PolicyChange _persist(String path, AccessMode mode, TargetKind kind) {
    final saved = config.commit({
      if (mode == AccessMode.write)
        configKeys.sandboxWriteGrants.global: ConfigEdit.set(
          {..._grants, path}.toList(),
        )
      else
        configKeys.sandboxReadGrants.global: ConfigEdit.set([
          for (final read in _reads)
            if (read.path != path) read,
          ReadGrant(path, kind),
        ]),
    });
    return switch (saved) {
      ConfigCommitted() => const PolicyApplied(),
      ConfigCommitFailed(:final message) => PolicyRejected(message),
    };
  }

  /// [outcome] as the model is told it.
  JobOutcome _told(FilesystemAccessOutcome outcome, AccessMode mode) {
    final read = mode == AccessMode.read;
    final access = read ? 'Read' : 'Write';
    return switch (outcome) {
      FilesystemAccessGranted(:final path) => JobSucceeded(
        read
            ? 'You may now read and execute $path. Retry the command.'
            : 'You may now write under $path. Retry the command.',
      ),
      FilesystemAccessAlreadyAllowed(:final path) => JobSucceeded(
        read
            ? 'Read access to $path is already allowed.'
            : 'Writes under $path are already allowed; nothing to ask.',
      ),
      FilesystemAccessWithdrawn() => const JobCanceled(
        'The access request was withdrawn.',
      ),
      FilesystemAccessDeclined(:final path) => JobFailed(
        'The user declined ${mode.name} access to $path. Do not ask again '
        'unless the user tells you to.',
      ),
      FilesystemAccessRefused(:final path, :final reason) => JobFailed(
        '$access access to $path cannot be requested: $reason.',
      ),
      FilesystemAccessFailed(:final path, :final reason) => JobFailed(
        grantScope == GrantScope.session
            ? 'Unable to grant ${mode.name}s under $path '
                  'for this session: $reason.'
            : '$access access to $path failed: $reason. '
                  'Fresh approval is required.',
      ),
    };
  }

  Command _setupCommand(SandboxSetupAction action) => Command(
    id: 'sandbox.${action.name}',
    title: action.title,
    glyph: '⛨',
    description: action.description,
    group: 'Sandbox',
    availability: readiness.map(
      (state) => state.setupActions.contains(action)
          ? const Available()
          : const Unavailable('no setup decision is pending'),
    ),
    body: CommandFlow(
      invoke: (_) async {
        if (!readiness.value.setupActions.contains(action)) {
          return const CommandRejected('Sandbox setup has changed.');
        }
        answerSetup(action);
        return const CommandRan();
      },
    ),
  );

  Command get _addParents => Command(
    id: 'sandbox.addParentAccess',
    title: 'Add Windows parent-folder access (UAC)',
    glyph: '⛨',
    group: 'Sandbox',
    description:
        'Allow reading parent folder attributes across sessions. '
        'Some commands and runtimes require this access.',
    availability: readiness.asyncMap(
      (state) async =>
          state is SandboxReady && await sandboxes.canAddParentAccess()
          ? const Available()
          : const Unavailable(
              'Parent access is not needed or setup is pending.',
            ),
    ),
    body: CommandFlow(
      invoke: (_) async {
        if (!await sandboxes.canAddParentAccess() ||
            readiness.value is! SandboxReady) {
          return const CommandRejected('Sandbox setup has changed.');
        }
        answerSetup(SandboxSetupAction.initializeWithParentAccess);
        return const CommandRan();
      },
    ),
  );

  Command get _resetCommand => Command(
    id: 'sandbox.reset',
    title: 'Reset sandbox',
    glyph: '⟲',
    description: 'Remove permissions added by Bestie and restart setup',
    group: 'Sandbox',
    availability: _availability,
    body: CommandFlow(
      invoke: _resetInvoke,
      running: sandboxModel == SandboxPlatformModel.windows
          ? 'Resetting the Windows sandbox. This can take a while. Please be '
                'patient.'
          : 'Resetting the sandbox…',
    ),
  );

  Command _forgetCommand(AccessMode mode) => Command(
    id: mode == AccessMode.read
        ? 'sandbox.forgetReadGrants'
        : 'sandbox.forgetWriteGrants',
    title: mode == AccessMode.read
        ? 'Forget granted read access'
        : 'Forget granted write directories',
    glyph: '⛨',
    description: mode == AccessMode.read
        ? 'Remove read grants. Writable folders remain readable.'
        : 'Remove write grants. Separate read grants remain.',
    group: 'Sandbox',
    availability: _availability,
    body: CommandFlow(
      invoke: (_) => _forget(mode),
      running: 'Rebuilding the sandbox…',
    ),
  );

  Stream<Availability> get _availability => readiness.map(_restingGate);

  Availability _restingGate(SandboxReadiness readiness) {
    return switch (readiness) {
      SandboxDisabled() => const Unavailable('the sandbox is off'),
      SandboxReady() || SandboxInitializationFailed() => const Available(),
      SandboxAwaitingInitialization() ||
      SandboxInitializationSkipped() => const Unavailable(
        'the sandbox has not been initialized yet',
      ),
      SandboxPreparingHost() || SandboxProvisioning() => const Unavailable(
        'the sandbox is still initializing',
      ),
    };
  }

  Future<CommandResult> _resetInvoke(Answers answers) async {
    if (_restingGate(readiness.value) case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    if (await reset() case PolicyRejected(:final reason)) {
      return CommandRejected(reason);
    }
    return switch (readiness.value) {
      SandboxReady() || SandboxAwaitingInitialization() => const CommandRan(),
      SandboxInitializationFailed(:final reason) => CommandRejected(reason),
      _ => const CommandRejected('Sandbox initialization is required.'),
    };
  }

  Future<CommandResult> _forget(AccessMode mode) async {
    if (_restingGate(readiness.value) case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    final read = mode == AccessMode.read;
    final forgotten = read ? _reads.map((g) => g.path).toList() : _grants;
    final saved = config.commit({
      if (read)
        configKeys.sandboxReadGrants.global:
            const ConfigEdit<List<ReadGrant>>.clear()
      else
        configKeys.sandboxWriteGrants.global:
            const ConfigEdit<List<String>>.clear(),
    });
    if (saved case ConfigCommitFailed(:final message)) {
      return CommandRejected(message);
    }
    _queue.withdrawAll();
    final result = await sandboxes.forget(mode: mode);
    if (result case PolicyRejected(:final reason)) {
      return CommandRejected(reason);
    }
    _forgotten.add(GrantsForgotten(paths: forgotten, mode: mode));
    return const CommandRan();
  }
}
