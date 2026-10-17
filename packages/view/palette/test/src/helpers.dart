import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:command_protocol/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

export 'package:command_protocol/testing.dart';

class MockCommandsUseCase extends Mock implements CommandsUseCase {}

class MockPane extends Mock implements Pane {}

Future<void> settle() => Future<void>.delayed(Duration.zero);

/// Lets `any()` stand in for what the palette hands the use case.
void registerPaletteFallbacks() {
  registerFallbackValue(simpleCommand('fallback'));
  registerFallbackValue(const Option<Object?>(value: null, label: ''));
  registerFallbackValue(
    PaneAction(
      key: const PrimaryKey(),
      label: '',
      invoke: () async => const PaneStay(),
    ),
  );
}

/// A command session the test publishes by hand, behind a mocked use case
/// that records what the palette asks of it.
final class SessionHarness {
  SessionHarness([CommandSession initial = const CommandSessionClosed()])
    : sessions = BehaviorSubject.seeded(initial) {
    when(() => commands.session).thenAnswer((_) => sessions.value);
    when(() => commands.sessionStream).thenAnswer((_) => sessions);
  }

  final commands = MockCommandsUseCase();
  final BehaviorSubject<CommandSession> sessions;

  CommandSession get session => sessions.value;

  void publish(CommandSession session) => sessions.add(session);

  Future<void> close() => sessions.close();
}

/// A pane that answers the questions the palette asks of one.
MockPane mockPane({
  String title = 'Installed',
  PaneFilter filter = PaneFilter.fuzzy,
  String? placeholder,
  String backLabel = 'Back',
}) {
  final pane = MockPane();
  when(() => pane.title).thenReturn(title);
  when(() => pane.filter).thenReturn(filter);
  when(() => pane.placeholder).thenReturn(placeholder);
  when(() => pane.backLabel).thenReturn(backLabel);
  return pane;
}

CommandEntry entry(
  Command command, {
  Availability availability = const Available(),
  CommandStatus? status,
}) => CommandEntry(
  command: command,
  availability: availability,
  status: status,
);

/// The command list over [commands], every one available unless listed in
/// [unavailable] or carrying a status in [statuses].
CommandSessionBrowsing browsing(
  List<Command> commands, {
  String? error,
  Map<String, String> unavailable = const {},
  Map<String, CommandStatus> statuses = const {},
}) => CommandSessionBrowsing(
  entries: [
    for (final command in commands)
      entry(
        command,
        availability: switch (unavailable[command.id]) {
          null => const Available(),
          final String reason => Unavailable(reason),
        },
        status: statuses[command.id],
      ),
  ],
  error: error,
);

CommandSessionCollecting collecting({
  required Command command,
  required Param param,
  List<Option<Object?>> options = const [],
  String? problem,
  List<String> trail = const [],
}) => CommandSessionCollecting(
  command: command,
  param: param,
  options: options,
  problem: problem,
  trail: trail,
);

CommandSessionInvoking invoking(
  Command command, {
  String? running,
  List<String> trail = const [],
}) => CommandSessionInvoking(command: command, running: running, trail: trail);

PaneSnapshot paneSnapshot({
  required int id,
  required Pane pane,
  PaneContent? content,
  PaneStatus? status,
  String? error,
  PaneAction? pendingAction,
  String listedQuery = '',
}) => PaneSnapshot(
  id: id,
  pane: pane,
  content: content,
  status: status,
  error: error,
  pendingAction: pendingAction,
  listedQuery: listedQuery,
);

/// Panes open under the Local Models group, [panes] last on top.
CommandSessionPane paneSession(
  List<PaneSnapshot> panes, {
  List<String> trail = const ['Local Models'],
}) => CommandSessionPane(
  trail: [...trail, for (final pane in panes) pane.pane.title],
  panes: panes,
);

/// One section per list of rows, titled by position.
PaneContent listing(List<List<PaneRow>> sections) => PaneContent([
  for (var index = 0; index < sections.length; index++)
    PaneSection(title: 'Section $index', rows: sections[index]),
]);
