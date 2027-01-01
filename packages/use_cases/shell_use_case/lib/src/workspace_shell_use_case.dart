import 'package:command_protocol/command_protocol.dart';
import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/src/shell_config_keys.dart';

/// Interactive terminals belong to the workspace across conversation changes.
@useCase
class WorkspaceShellUseCase implements CommandContribution {
  WorkspaceShellUseCase({
    required this.repository,
    required this.environment,
    required this.config,
    required this.configKeys,
  }) {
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

  final ShellRepository repository;
  final ShellEnvironment environment;
  final ConfigKeyResolver config;
  final ShellConfigKeys configKeys;

  /// Snapshot of the shells the user drives, in the order they were opened.
  List<ShellSessionSummary> get userShells => _onlyUser(repository.sessions);

  /// Emits [userShells] each time the roster changes.
  Stream<List<ShellSessionSummary>> get userShellsStream =>
      repository.sessionsStream.map(_onlyUser);

  /// The live session registered under [id], or null once it has been closed.
  ShellSession? sessionFor(ShellSessionId id) => repository.sessionFor(id);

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
          scrollbackBytes: configKeys.scrollbackBytes(config),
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
}
