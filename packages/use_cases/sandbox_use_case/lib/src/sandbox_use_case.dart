import 'dart:async';

import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:path_plus/path_plus.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/src/sandbox_config_keys.dart';
import 'package:sandbox_use_case/src/sandbox_platform_model.dart';
import 'package:sandbox_use_case/src/sandbox_tools.dart';
import 'package:sandbox_use_case/src/write_access_job.dart';
import 'package:sandbox_use_case/src/write_access_outcome.dart';
import 'package:sandbox_use_case/src/write_access_queue.dart';
import 'package:sandbox_use_case/src/write_access_request.dart';
import 'package:sandbox_use_case/src/write_grants_forgotten.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Plans the session's confinement: the one [SandboxPlan] every feature that
/// runs the agent's programs composes over, widened as the user allows the
/// agent's programs to write beyond the workspace.
@useCase
class SandboxUseCase implements CommandContribution, ToolResponder {
  SandboxUseCase({
    required this.sandboxes,
    required this.config,
    required this.configKeys,
    required this.sandboxModel,
    this.grantScope = WriteGrantScope.persistent,
  });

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
  final WriteGrantScope grantScope;

  /// The palette registers once and follows each command's availability.
  @override
  late final List<Command> commands = [
    _resetCommand,
    _forgetWriteGrantsCommand,
  ];

  @override
  ToolDefinitions get definitions => sandboxToolDefinitions;

  final WriteAccessQueue _queue = WriteAccessQueue();
  final StreamController<WriteGrantsForgotten> _forgotten =
      StreamController<WriteGrantsForgotten>.broadcast();
  final Set<String> _declined = {};
  StreamSubscription<ConfigChange>? _configSub;
  late _Session _session;
  int _asked = 0;

  /// Where the session's sandbox stands since startup, as it moves.
  ValueStream<SandboxReadiness> get readiness => sandboxes.readiness;

  /// The ask in front of the user, or null when there is none, as it moves.
  ValueStream<WriteAccessRequest?> get pendingWriteAccess => _queue.head;

  /// Each time the user takes back their write grants, once the sandbox has
  /// been rebuilt without them.
  Stream<WriteGrantsForgotten> get writeGrantsForgotten => _forgotten.stream;

  /// Plans confinement for a session on [platform]: working in its working
  /// directory, as the user whose home it names, with programs staging files
  /// in its temp directory, where the agent's programs live under
  /// [programRoots]. Provisioning starts at once on a prepared host;
  /// otherwise it waits at the gate for [initialize].
  SandboxPlan setupSandbox({
    required OSPlatform platform,
    required List<String> programRoots,
    String? workingDirectory,
  }) {
    final workspaceRoot = workingDirectory ?? platform.workingDirectory;
    final base = sandboxModel.baseline(
      platform: platform,
      workspaceRoot: workspaceRoot,
      programRoots: programRoots,
      network: config.resolve(configKeys.sandboxNetworkTier.global),
    );
    _session = _Session(platform: platform, base: base);
    _configSub ??= config.immediateChanges
        .where(configKeys.affectedBy)
        .listen((_) => _refresh());
    return _refresh();
  }

  SandboxSpec get _base => _session.base.copyWith(
    network: config.resolve(configKeys.sandboxNetworkTier.global),
  );

  SandboxPlan _refresh() {
    if (!config.resolve(configKeys.sandboxAgentShell.global)) {
      _queue.withdrawAll();
      sandboxes.adopt(const SandboxOff());
      return const SandboxOff();
    }
    final plan = SandboxPlanned(
      spec: _base.withWriteGrants(_grants),
      failClosed: config.resolve(configKeys.sandboxFailClosed.global),
    );
    sandboxes.adopt(plan, grantScope: grantScope);
    return plan;
  }

  /// Waits for startup to finish or require a decision, without initiating
  /// any interactive host preparation.
  Future<SandboxSettled> get startup => switch (sandboxes.plan) {
    SandboxOff() => Future.value(const SandboxReady()),
    SandboxPlanned() => readiness.whereType<SandboxSettled>().first,
  };

  /// The user's answer to the sandbox gate.
  Future<void> initialize() => sandboxes.initialize();

  /// Reverses every grant and starts over.
  Future<void> reset() => sandboxes.reset();

  /// The user's answer to the ask [id]; ignored for an ask no longer waiting.
  void answerWriteAccess(String id, {required bool allow}) =>
      _queue.answer(id, allow: allow);

  @override
  Future<Job> respond(ToolCallInvocation invocation) async {
    final path = (invocation.arguments['path'] as String?)?.trim() ?? '';
    final reason = (invocation.arguments['reason'] as String?)?.trim() ?? '';
    if (path.isEmpty) {
      return Job.failed('$requestWriteAccessName requires a non-empty "path".');
    }
    final id = 'write-access-${++_asked}';
    final job = WriteAccessJob(onStop: () => _queue.withdraw(id));
    final asked = WriteAccessRequest(
      id: id,
      path: path,
      shownPath: path,
      reason: reason,
      agentId: invocation.agentId,
      callId: invocation.callId,
    );
    unawaited(
      _requestWriteAccess(
        asked,
      ).then((outcome) => job.complete(_told(outcome))),
    );
    return job;
  }

  Future<void> dispose() async {
    await _configSub?.cancel();
    await _queue.dispose();
    await _forgotten.close();
  }

  List<String> get _grants =>
      config.resolve(configKeys.sandboxWriteGrants.global);

  Future<WriteAccessOutcome> _requestWriteAccess(WriteAccessRequest asked) =>
      switch (sandboxes.plan) {
        SandboxOff() => Future.value(WriteAccessAlreadyAllowed(asked.path)),
        SandboxPlanned(:final spec) => _requestUnder(asked, spec),
      };

  Future<WriteAccessOutcome> _requestUnder(
    WriteAccessRequest asked,
    SandboxSpec spec,
  ) async {
    final directory = _session.normalize(asked.path);
    if (_session.writable(spec, directory)) {
      return WriteAccessAlreadyAllowed(directory);
    }
    final refusal = _session.refusalFor(directory, spec.deniedReads);
    if (refusal != null) return WriteAccessRefused(directory, refusal);
    if (_declined.contains(directory)) return WriteAccessDeclined(directory);

    final request = WriteAccessRequest(
      id: asked.id,
      path: directory,
      shownPath: _session.shorten(directory),
      reason: asked.reason,
      agentId: asked.agentId,
      callId: asked.callId,
    );
    return switch (await _queue.enqueue(request)) {
      WriteAccessAnswer.allowed => _grant(directory),
      WriteAccessAnswer.declined => _decline(directory),
      WriteAccessAnswer.withdrawn => Future.value(
        WriteAccessDeclined(directory),
      ),
    };
  }

  Future<WriteAccessOutcome> _decline(String directory) async {
    _declined.add(directory);
    return WriteAccessDeclined(directory);
  }

  Future<WriteAccessOutcome> _grant(String directory) async {
    final current = sandboxes.plan;
    if (current is! SandboxPlanned) {
      return WriteAccessDeclined(directory);
    }
    if (grantScope == WriteGrantScope.persistent) {
      final saved = config.commit({
        configKeys.sandboxWriteGrants.global: ConfigEdit.set(
          {..._grants, directory}.toList(),
        ),
      });
      if (saved case ConfigCommitFailed(:final message)) {
        return WriteAccessRefused(directory, message);
      }
    }
    return switch (await sandboxes.replan(
      current.spec.withWriteGrants([directory]),
    )) {
      SandboxAcquired() => WriteAccessGranted(directory),
      SandboxInitializing() => WriteAccessFailed(
        directory,
        'the sandbox is still initializing',
      ),
      SandboxRefused(:final reason) ||
      SandboxUnavailable(:final reason) => WriteAccessFailed(directory, reason),
      SandboxConsentDeclined(:final path) => WriteAccessFailed(
        directory,
        'consent declined for $path',
      ),
      SandboxProvisioningFailed(:final operation, :final reason) =>
        WriteAccessFailed(directory, '$operation: $reason'),
    };
  }

  /// [outcome] as the model is told it.
  JobOutcome _told(WriteAccessOutcome outcome) => switch (outcome) {
    WriteAccessGranted(:final path) => JobSucceeded(
      'You may now write under $path. Retry the command.',
    ),
    WriteAccessAlreadyAllowed(:final path) => JobSucceeded(
      'Writes under $path are already allowed; nothing to ask.',
    ),
    WriteAccessDeclined(:final path) => JobFailed(
      'The user declined write access to $path. Do not ask again for this '
      'directory unless the user tells you to.',
    ),
    WriteAccessRefused(:final path, :final reason) => JobFailed(
      'Write access to $path cannot be requested: $reason.',
    ),
    WriteAccessFailed(:final path, :final reason) => JobFailed(
      grantScope == WriteGrantScope.session
          ? 'Unable to grant writes under $path for this session: $reason.'
          : 'The user allowed writes under $path and it is saved for the next '
                'launch, but the sandbox could not be rebuilt now: $reason.',
    ),
  };

  Command get _resetCommand => Command(
    id: 'sandbox.reset',
    title: 'Reset sandbox',
    glyph: '⟲',
    description: 'Reverse every sandbox grant on this machine and rebuild',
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

  Command get _forgetWriteGrantsCommand => Command(
    id: 'sandbox.forgetWriteGrants',
    title: 'Forget granted write directories',
    glyph: '⛨',
    description:
        'Take back every directory beyond the workspace the agent was '
        'allowed to write to',
    group: 'Sandbox',
    availability: _availability,
    body: CommandFlow(
      invoke: _forgetWriteGrantsInvoke,
      running: 'Rebuilding the sandbox…',
    ),
  );

  Stream<Availability> get _availability => Rx.defer(
    () => Rx.merge([
      readiness.map(_restingGate),
      config.changes
          .where((change) => change.containsKey(configKeys.sandboxAgentShell))
          .map((_) => _restingGate(readiness.value)),
    ]),
    reusable: true,
  );

  Availability _restingGate(SandboxReadiness readiness) {
    if (sandboxes.plan is SandboxOff) {
      return const Unavailable('the sandbox is off');
    }
    return switch (readiness) {
      SandboxReady() || SandboxInitializationFailed() => const Available(),
      SandboxAwaitingInitialization() => const Unavailable(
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
    await reset();
    return const CommandRan();
  }

  Future<CommandResult> _forgetWriteGrantsInvoke(Answers answers) async {
    if (_restingGate(readiness.value) case Unavailable(:final reason)) {
      return CommandRejected(reason);
    }
    final forgotten = _grants;
    final saved = config.commit({
      configKeys.sandboxWriteGrants.global:
          const ConfigEdit<List<String>>.clear(),
    });
    if (saved case ConfigCommitFailed(:final message)) {
      return CommandRejected(message);
    }
    _declined.clear();
    await sandboxes.replan(_base);
    _forgotten.add(WriteGrantsForgotten(directories: forgotten));
    return const CommandRan();
  }
}

/// What a session was planned around, for reading the paths the agent asks
/// about against it.
final class _Session {
  const _Session({required this.platform, required this.base});

  final OSPlatform platform;

  /// The policy before any of the user's write grants.
  final SandboxSpec base;

  UserPaths get paths => platform.paths;

  /// [raw] as an absolute, normalized directory: `~` is the home directory
  /// and a relative path is taken from the workspace.
  String normalize(String raw) => paths.resolve(raw, from: base.workspaceRoot);

  /// [directory] as the user knows it: their home shortened to `~`.
  String shorten(String directory) => paths.shortenHome(directory);

  /// Whether [spec] already lets programs write under [directory].
  bool writable(SandboxSpec spec, String directory) =>
      spec.writableRoots.any((root) => paths.covers(root, directory));

  /// Why [directory] is not one the sandbox will open, or null when it may be
  /// put to the user.
  String? refusalFor(String directory, List<String> deniedReads) {
    if (paths.isFilesystemRoot(directory)) {
      return 'it is the whole filesystem';
    }
    if (paths.isHome(directory)) {
      return 'it is the whole home directory';
    }
    if (deniedReads.any((secret) => paths.covers(secret, directory))) {
      return 'it holds secrets the sandbox keeps from the agent';
    }
    return null;
  }
}
