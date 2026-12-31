import 'dart:async';

import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/src/commands_use_case.dart';
import 'package:commands_use_case/src/session/command_open_request_result.dart';
import 'package:commands_use_case/src/session/command_session.dart';
import 'package:commands_use_case/src/session/command_session_data.dart';
import 'package:commands_use_case/src/session/command_session_input.dart';
import 'package:commands_use_case/src/session/command_session_output.dart';
import 'package:commands_use_case/src/session/options_watcher.dart';
import 'package:commands_use_case/src/session/pane_watcher.dart';
import 'package:commands_use_case/src/session/status_watcher.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';

/// Runs one command session over the catalog: the list, a command's flow,
/// and the pane stack, following every stream the commands provide.
@PartOf(CommandsUseCase)
final class CommandSessionLogic extends LogicBlock<CommandSessionState> {
  CommandSessionLogic({required List<Command> commands}) {
    set(CommandSessionData(catalog: commands));
    set(OptionsWatcher(onOptions: (options) => input(OptionsLoaded(options))));
    set(
      PaneWatcher(
        onContent: (content) => input(PaneContentLoaded(content)),
        onStatus: (status) => input(PaneStatusChanged(status)),
        onFailed: (error) => input(PaneStreamFailed('$error')),
      ),
    );
    set(
      StatusWatcher(
        onStatus: (command, status) =>
            input(CommandStatusChanged(command.id, status)),
      ),
    );
    set(ClosedState());
    set(BrowsingState());
    set(CollectingState());
    set(InvokingState());
    set(ViewingPaneState());
  }

  final List<StreamSubscription<Availability>> _availabilitySubs = [];

  @override
  void onStart() {
    for (final command in get<CommandSessionData>().catalog) {
      _availabilitySubs.add(
        command.availability.listen(
          (availability) =>
              input(AvailabilityChanged(command.id, availability)),
        ),
      );
    }
  }

  @override
  void onStop() {
    for (final sub in _availabilitySubs) {
      unawaited(sub.cancel());
    }
    _availabilitySubs.clear();
    get<OptionsWatcher>().watch(null);
    get<PaneWatcher>().watch(null);
    get<StatusWatcher>().stop();
  }

  @override
  Transition getInitialState() => to<ClosedState>();
}

// ── States ────────────────────────────────────────────────

@model
@PartOf(CommandsUseCase)
sealed class CommandSessionState extends StateLogic<CommandSessionState> {
  CommandSessionState() {
    on<AvailabilityChanged>((input) {
      data.availability[input.commandId] = input.availability;
      if (this is OpenState) output(const SessionChanged());
      return toSelf();
    });
  }

  CommandSessionData get data => get<CommandSessionData>();

  /// The session as a front end sees it right now.
  CommandSession get snapshot;

  List<PaneSnapshot> get _paneSnapshots => [
    for (final frame in data.panes)
      PaneSnapshot(
        id: frame.id,
        pane: frame.pane,
        content: frame.content,
        status: frame.status,
        error: frame.error,
        pendingAction: frame.pendingAction,
        listedQuery: frame.listedQuery,
      ),
  ];
}

@model
final class ClosedState extends CommandSessionState {
  ClosedState() {
    on<OpenSession>((_) {
      data.error = null;
      return to<BrowsingState>();
    });
    on<OpenRequested>(_openRequested);
  }

  Transition _openRequested(OpenRequested input) {
    final request = input.request;
    final result = input.result;
    final command = data.catalog
        .where((candidate) => candidate.id == request.commandId)
        .firstOrNull;
    if (command == null) {
      return _reject(
        result,
        CommandOpenFailure.unknownCommand,
        'Unknown command: ${request.commandId}',
      );
    }
    if (data.availabilityOf(command) case Unavailable(:final reason)) {
      return _reject(result, CommandOpenFailure.unavailable, reason);
    }
    return switch (command.body) {
      final CommandFlow flow => _openFlow(
        command,
        flow,
        request.launchContext,
        result,
      ),
      CommandPane(:final pane) => _openDirectPane(command, pane, result),
    };
  }

  Transition _openFlow(
    Command command,
    CommandFlow flow,
    CommandLaunchContext? context,
    CommandOpenRequestResult result,
  ) {
    if (context != null &&
        (flow.nextWithContext == null ||
            flow.acceptsLaunchContext?.call(context) == false)) {
      return _reject(
        result,
        CommandOpenFailure.unsupportedLaunchContext,
        'Command does not accept launch context: ${command.id}',
      );
    }
    data.beginFlow(command, flow, launchContext: context);
    final param = flow.nextParam(data.answers, context);
    if (param == null) {
      result.value = const CommandOpened();
      return to<InvokingState>();
    }
    data.prepareParam(param);
    get<OptionsWatcher>().watch(param);
    result.value = const CommandOpened();
    return to<CollectingState>();
  }

  Transition _openDirectPane(
    Command command,
    Pane pane,
    CommandOpenRequestResult result,
  ) {
    data.openPane(command, pane);
    get<PaneWatcher>().watch(data.pane);
    result.value = const CommandOpened();
    return to<ViewingPaneState>();
  }

  Transition _reject(
    CommandOpenRequestResult result,
    CommandOpenFailure failure,
    String? reason,
  ) {
    result.value = CommandOpenRejected(failure, reason: reason);
    data.endFlow();
    return toSelf();
  }

  @override
  CommandSession get snapshot => const CommandSessionClosed();
}

/// Any state with the command list up; ending the session (however that
/// happens) lands back on [ClosedState].
@model
sealed class OpenState extends CommandSessionState {
  OpenState() {
    on<OpenRequested>((input) {
      input.result.value = const CommandOpenRejected(
        CommandOpenFailure.sessionAlreadyOpen,
        reason: 'A command session is already open',
      );
      return toSelf();
    });
    on<EndSession>((_) => _end());
  }

  Transition _end() {
    get<OptionsWatcher>().watch(null);
    get<PaneWatcher>().watch(null);
    data
      ..endFlow()
      ..endPanes();
    return to<ClosedState>();
  }

  /// Starts collecting [command]'s parameters, or runs it when it has none.
  Transition beginCommand(Command command, CommandFlow flow) {
    data.beginFlow(command, flow);
    final param = flow.nextParam(data.answers, data.launchContext);
    if (param == null) return to<InvokingState>();
    data.prepareParam(param);
    get<OptionsWatcher>().watch(param);
    return to<CollectingState>();
  }

  /// Returns to wherever the finished flow started, the visible pane or the
  /// command list, showing [error] there.
  Transition leaveFlow({String? error}) {
    data.endFlow();
    if (!data.hasPanes) {
      data.error = error;
      return to<BrowsingState>();
    }
    data.pane.error = error;
    get<PaneWatcher>().watch(data.pane);
    return to<ViewingPaneState>();
  }

  Transition _updated() {
    output(const SessionChanged());
    return toSelf();
  }
}

/// The command list shows, each entry following its command's status.
@model
final class BrowsingState extends OpenState {
  BrowsingState() {
    onEnter(() => get<StatusWatcher>().watch(data.catalog));
    onExit(() {
      get<StatusWatcher>().stop();
      data.statuses.clear();
    });
    on<CommandStatusChanged>((input) {
      switch (input.status) {
        case null:
          data.statuses.remove(input.commandId);
        case final CommandStatus status:
          data.statuses[input.commandId] = status;
      }
      return _updated();
    });
    on<ActivateCommand>((input) {
      final command = input.command;
      if (data.availabilityOf(command) is Unavailable) return toSelf();
      return switch (command.body) {
        final CommandFlow flow => beginCommand(command, flow),
        CommandPane(:final pane) => _openPane(command, pane),
      };
    });
  }

  @override
  CommandSession get snapshot => CommandSessionBrowsing(
    entries: [
      for (final command in data.catalog)
        CommandEntry(
          command: command,
          availability: data.availabilityOf(command),
          status: data.statuses[command.id],
        ),
    ],
    error: data.error,
  );

  Transition _openPane(Command command, Pane pane) {
    data.openPane(command, pane);
    get<PaneWatcher>().watch(data.pane);
    return to<ViewingPaneState>();
  }
}

/// A command is collecting one parameter at a time.
@model
final class CollectingState extends OpenState {
  CollectingState() {
    on<OptionsLoaded>((input) {
      data.options = input.options;
      return _updated();
    });
    on<SearchOptions>((input) {
      get<OptionsWatcher>().query(input.query);
      return toSelf();
    });
    on<SelectOptionScope>((input) {
      get<OptionsWatcher>().select(input.scope);
      return toSelf();
    });
    on<SubmitText>(_onSubmitText);
    on<SubmitChoice>(_onSubmitChoice);
    on<SubmitChoices>(_onSubmitChoices);
    on<SubmitConfirm>(_onSubmitConfirm);
    on<GoBack>(_onBack);
  }

  @override
  CommandSession get snapshot => CommandSessionCollecting(
    command: data.active!,
    param: data.currentParam!,
    options: data.options,
    problem: data.problem,
    trail: data.trail,
  );

  Transition _onSubmitText(SubmitText input) {
    final text = input.text.trim();
    switch (data.currentParam) {
      case final TextParam param:
        final problem = param.validate?.call(input.text);
        if (problem != null) return _reject(problem);
        data.answers = data.answers.put(param.key, input.text);
        return _advance();
      case final NumberParam<int> param:
        return _submitNumber(param, int.tryParse(text));
      case final NumberParam<double> param:
        return _submitNumber(param, double.tryParse(text));
      case final NumberParam param:
        return _submitNumber(param, num.tryParse(text));
      case _:
        return toSelf();
    }
  }

  Transition _submitNumber<T extends num>(NumberParam<T> param, T? value) {
    if (value == null) return _reject('Enter a number');
    final min = param.min;
    if (min != null && value < min) return _reject('Must be at least $min');
    final max = param.max;
    if (max != null && value > max) return _reject('Must be at most $max');
    data.answers = data.answers.put(param.key, value);
    return _advance();
  }

  Transition _onSubmitChoice(SubmitChoice input) {
    if (data.currentParam case final ChoiceParam<Object?> param) {
      data.answers = data.answers.put(param.key, input.option.value);
      return _advance();
    }
    return toSelf();
  }

  Transition _onSubmitChoices(SubmitChoices input) {
    if (data.currentParam case final MultiChoiceParam<Object?> param) {
      final count = input.indexes.length;
      final min = param.min;
      if (min != null && count < min) return _reject('Pick at least $min');
      final max = param.max;
      if (max != null && count > max) return _reject('Pick at most $max');
      if (input.indexes.any((index) => index >= data.options.length)) {
        return _reject('Pick from the listed options');
      }
      final indexes = input.indexes.toList()..sort();
      data.answers = data.answers.put(
        param.key,
        param.answerFor(data.options, indexes),
      );
      return _advance();
    }
    return toSelf();
  }

  Transition _onSubmitConfirm(SubmitConfirm input) {
    if (data.currentParam case final ConfirmParam param) {
      data.answers = data.answers.put(param.key, true);
      return _advance();
    }
    return toSelf();
  }

  Transition _onBack(GoBack input) {
    final watcher = get<OptionsWatcher>();
    if (data.answers.isEmpty) {
      watcher.watch(null);
      return leaveFlow();
    }
    data.answers = data.answers.pop();
    final param = data.flow!.nextParam(data.answers, data.launchContext);
    if (param == null) {
      watcher.watch(null);
      return to<InvokingState>();
    }
    data.prepareParam(param);
    watcher.watch(param);
    return _updated();
  }

  Transition _reject(String problem) {
    data.problem = problem;
    return _updated();
  }

  Transition _advance() {
    data.problem = null;
    final param = data.flow!.nextParam(data.answers, data.launchContext);
    final watcher = get<OptionsWatcher>();
    if (param == null) {
      watcher.watch(null);
      return to<InvokingState>();
    }
    data.prepareParam(param);
    watcher.watch(param);
    return _updated();
  }
}

/// A command is running with its answers.
@model
final class InvokingState extends OpenState {
  InvokingState() {
    onEnter(() {
      async(data.flow!.invoke(data.answers))
          .input(InvokeSettled.new)
          .errorInput((error) => InvokeSettled(CommandRejected('$error')));
    });
    on<InvokeSettled>((input) {
      switch (input.result) {
        case CommandShowPane(:final pane):
          if (data.hasPanes) {
            data.pushPane(pane);
          } else {
            data.openPane(data.active!, pane);
          }
          return leaveFlow();
        case CommandRan():
          return data.hasPanes ? leaveFlow() : _end();
        case CommandRejected(:final reason):
          return leaveFlow(error: reason);
      }
    });
  }

  @override
  CommandSession get snapshot => CommandSessionInvoking(
    command: data.active!,
    running: data.flow?.running,
    trail: data.trail,
  );
}

/// Panes are open: the visible one is followed for its content and status,
/// and runs the actions it is handed.
@model
final class ViewingPaneState extends OpenState {
  ViewingPaneState() {
    on<PaneContentLoaded>((input) {
      frame.content = input.content;
      return _updated();
    });
    on<PaneStatusChanged>((input) {
      frame.status = input.status;
      return _updated();
    });
    on<PaneStreamFailed>((input) {
      frame.error = input.reason;
      return _updated();
    });
    on<SearchPane>((input) {
      final frame = data.pane
        ..listedQuery = input.query
        ..error = null;
      get<PaneWatcher>().query(frame);
      return _updated();
    });
    on<RunPaneAction>((input) => _run(input.action));
    on<GoBack>((_) => _pop());
    on<PaneActionSettled>((input) {
      final frame = data.frameById(input.frameId);
      if (frame == null || frame != data.pane) return toSelf();
      frame.pendingAction = null;
      return _settle(input.result);
    });
  }

  @override
  CommandSession get snapshot =>
      CommandSessionPane(trail: data.trail, panes: _paneSnapshots);

  PaneFrame get frame => data.pane;

  Transition _run(PaneAction action) {
    if (frame.pendingAction != null) return toSelf();
    final running = frame
      ..pendingAction = action
      ..error = null;
    async(action.invoke())
        .input((result) => PaneActionSettled(running.id, result))
        .errorInput(
          (error) => PaneActionSettled(running.id, PaneRejected('$error')),
        );
    return _updated();
  }

  Transition _settle(PaneActionResult result) => switch (result) {
    PaneStay() => _updated(),
    PaneClose() => _end(),
    PanePop() => _pop(),
    PaneRejected(:final reason) => _reject(reason),
    PanePush(:final pane) => _push(pane),
    PaneOpenCommand(:final command) => _openCommand(command),
  };

  Transition _reject(String reason) {
    frame.error = reason;
    return _updated();
  }

  Transition _push(Pane pane) {
    data.pushPane(pane);
    get<PaneWatcher>().watch(data.pane);
    return _updated();
  }

  Transition _openCommand(Command command) => switch (command.body) {
    final CommandFlow flow => _beginFlow(command, flow),
    CommandPane(:final pane) => _push(pane),
  };

  Transition _beginFlow(Command command, CommandFlow flow) {
    get<PaneWatcher>().watch(null);
    frame.error = null;
    return beginCommand(command, flow);
  }

  Transition _pop() {
    final watcher = get<PaneWatcher>();
    data.panes.removeLast();
    if (!data.hasPanes) {
      watcher.watch(null);
      data.endPanes();
      return to<BrowsingState>();
    }
    data.pane.error = null;
    watcher.watch(data.pane);
    return _updated();
  }
}
