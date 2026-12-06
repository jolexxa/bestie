import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/src/session/command_open_request_result.dart';
import 'package:commands_use_case/src/session/command_session.dart';
import 'package:commands_use_case/src/session/command_session_input.dart';
import 'package:commands_use_case/src/session/command_session_logic.dart';
import 'package:commands_use_case/src/session/command_session_output.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:rxdart/rxdart.dart';

/// Every feature's commands, and the one session that lists, collects and
/// runs them.
@useCase
class CommandsUseCase {
  CommandsUseCase({required List<CommandContribution> contributions})
    : commands = List.unmodifiable([
        for (final contribution in contributions) ...contribution.commands,
      ]) {
    final ids = <String>{};
    for (final command in commands) {
      if (!ids.add(command.id)) {
        throw ArgumentError.value(
          command.id,
          'contributions',
          'contributed more than once',
        );
      }
    }
    _logic = CommandSessionLogic(commands: commands)..start();
    _sessions = BehaviorSubject.seeded(_logic.value.snapshot);
    _binding = _logic.bind()
      ..onState<CommandSessionState>((_) => _publish())
      ..onOutput<SessionChanged>((_) => _publish());
  }

  /// Every contributed command, in contribution order.
  final List<Command> commands;

  late final CommandSessionLogic _logic;
  late final LogicBlockBinding<CommandSessionState> _binding;
  late final BehaviorSubject<CommandSession> _sessions;

  /// Where the session stands right now.
  CommandSession get session => _sessions.value;

  /// Where the session stands, now and as it changes.
  ValueStream<CommandSession> get sessionStream => _sessions.stream;

  /// Brings the command list up.
  void open() => _logic.input(const OpenSession());

  /// Opens the requested command without visiting the command browser.
  CommandOpenResult openRequest(CommandOpenRequest request) {
    final result = CommandOpenRequestResult();
    _logic.input(OpenRequested(request, result));
    return result.value;
  }

  /// Takes the command list down, whatever it was doing.
  void end() => _logic.input(const EndSession());

  /// Runs [command], begins collecting its parameters, or opens its pane.
  void activate(Command command) => _logic.input(ActivateCommand(command));

  /// Offers typed text for the text or number param being collected.
  void submitText(String text) => _logic.input(SubmitText(text));

  /// Offers [option] for the choice param being collected.
  void submitChoice(Option<Object?> option) =>
      _logic.input(SubmitChoice(option));

  /// Offers the options at [indexes] for the multi-choice param being
  /// collected.
  void submitChoices(List<int> indexes) => _logic.input(SubmitChoices(indexes));

  /// Answers the confirm param being collected.
  void confirm() => _logic.input(const SubmitConfirm());

  /// Re-lists a searchable choice param for [query].
  void searchOptions(String query) => _logic.input(SearchOptions(query));

  /// Re-lists a scoped choice param under [scope].
  void selectOptionScope(Object? scope) =>
      _logic.input(SelectOptionScope(scope));

  /// Steps back one answer, out of the flow, or off the visible pane.
  void back() => _logic.input(const GoBack());

  /// Tells the visible pane its query; a search pane re-lists for it.
  void searchPane(String query) => _logic.input(SearchPane(query));

  /// Runs [action] on the visible pane.
  void runPaneAction(PaneAction action) => _logic.input(RunPaneAction(action));

  void _publish() => _sessions.add(_logic.value.snapshot);

  Future<void> dispose() async {
    _binding.dispose();
    _logic
      ..stop()
      ..dispose();
    await _sessions.close();
  }
}
