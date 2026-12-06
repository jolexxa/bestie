import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/src/commands_use_case.dart';
import 'package:intentions/intentions.dart';

/// Shared mutable state for the command session state machine.
@model
@PartOf(CommandsUseCase)
final class CommandSessionData {
  CommandSessionData({required this.catalog});

  /// Every command the session can offer, in contribution order.
  final List<Command> catalog;

  /// Latest availability observed per command id; absent means available.
  final Map<String, Availability> availability = {};

  /// Latest status reported per command id while the list shows; absent
  /// means nothing to report.
  final Map<String, CommandStatus> statuses = {};

  /// Rejection reason from the last command run from the list.
  String? error;

  /// Open panes, the visible one last.
  final List<PaneFrame> panes = [];

  /// The command that opened the first pane; null when no pane is open.
  Command? paneOrigin;

  Command? active;
  CommandFlow? flow;
  CommandLaunchContext? launchContext;
  Param? currentParam;
  Answers answers = const Answers.empty();
  List<Option<Object?>> options = const [];

  /// Validation problem for the value currently being collected.
  String? problem;

  int _nextFrameId = 0;

  Availability availabilityOf(Command command) =>
      availability[command.id] ?? const Available();

  void beginFlow(
    Command command,
    CommandFlow commandFlow, {
    CommandLaunchContext? launchContext,
  }) {
    active = command;
    flow = commandFlow;
    this.launchContext = launchContext;
    answers = const Answers.empty();
    error = null;
  }

  void prepareParam(Param param) {
    currentParam = param;
    options = const [];
    problem = null;
  }

  bool get hasPanes => panes.isNotEmpty;

  /// The breadcrumb for the open panes, led by the opening command's group;
  /// empty when none are open.
  List<String> get trail => [
    ?paneOrigin?.group,
    for (final frame in panes) frame.pane.title,
  ];

  /// The visible pane.
  PaneFrame get pane => panes.last;

  PaneFrame? frameById(int id) =>
      panes.where((frame) => frame.id == id).firstOrNull;

  void openPane(Command command, Pane pane) {
    paneOrigin = command;
    panes.clear();
    pushPane(pane);
    error = null;
  }

  void pushPane(Pane pane) =>
      panes.add(PaneFrame(id: _nextFrameId++, pane: pane));

  void endPanes() {
    panes.clear();
    paneOrigin = null;
  }

  void endFlow() {
    active = null;
    flow = null;
    launchContext = null;
    currentParam = null;
    answers = const Answers.empty();
    options = const [];
    problem = null;
  }
}

/// One open pane in the session's stack and what its streams have said.
@model
@PartOf(CommandsUseCase)
final class PaneFrame {
  PaneFrame({required this.id, required this.pane});

  /// Stable for the pane's time on the stack.
  final int id;

  final Pane pane;

  /// The latest listing; null until the first one arrives.
  PaneContent? content;

  PaneStatus? status;

  /// Why the pane's last action or stream failed.
  String? error;

  /// The action still running; further actions wait for it.
  PaneAction? pendingAction;

  /// The query the pane was last listed for; only a search pane uses it.
  String listedQuery = '';
}
