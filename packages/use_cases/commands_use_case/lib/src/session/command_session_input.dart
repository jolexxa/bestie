import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/src/session/command_open_request_result.dart';
import 'package:intentions/intentions.dart';

@model
sealed class CommandSessionInput {
  const CommandSessionInput();
}

/// The command list came up.
@model
final class OpenSession extends CommandSessionInput {
  const OpenSession();
}

/// Open one command directly and synchronously report the outcome.
@model
final class OpenRequested extends CommandSessionInput {
  const OpenRequested(this.request, this.result);

  final CommandOpenRequest request;
  final CommandOpenRequestResult result;
}

/// The command list went away, whatever it was doing.
@model
final class EndSession extends CommandSessionInput {
  const EndSession();
}

/// Run [command], or begin collecting its parameters, or open its pane.
@model
final class ActivateCommand extends CommandSessionInput {
  const ActivateCommand(this.command);

  final Command command;
}

/// Offer typed text for a text or number param.
@model
final class SubmitText extends CommandSessionInput {
  const SubmitText(this.text);

  final String text;
}

/// Offer [option] for a choice param.
@model
final class SubmitChoice extends CommandSessionInput {
  const SubmitChoice(this.option);

  final Option<Object?> option;
}

/// Offer the options at [indexes] for a multi-choice param.
@model
final class SubmitChoices extends CommandSessionInput {
  const SubmitChoices(this.indexes);

  final List<int> indexes;
}

/// Answer a confirm param.
@model
final class SubmitConfirm extends CommandSessionInput {
  const SubmitConfirm();
}

/// Re-list a searchable choice param for [query].
@model
final class SearchOptions extends CommandSessionInput {
  const SearchOptions(this.query);

  final String query;
}

/// Re-list a scoped choice param under [scope].
@model
final class SelectOptionScope extends CommandSessionInput {
  const SelectOptionScope(this.scope);

  final Object? scope;
}

/// Step back one collected answer, or out of the flow, or off the visible
/// pane.
@model
final class GoBack extends CommandSessionInput {
  const GoBack();
}

/// The visible pane's query changed.
@model
final class SearchPane extends CommandSessionInput {
  const SearchPane(this.query);

  final String query;
}

/// Run [action] on the visible pane.
@model
final class RunPaneAction extends CommandSessionInput {
  const RunPaneAction(this.action);

  final PaneAction action;
}

/// The current param's option list arrived on its stream.
@model
final class OptionsLoaded extends CommandSessionInput {
  const OptionsLoaded(this.options);

  final List<Option<Object?>> options;
}

@model
final class AvailabilityChanged extends CommandSessionInput {
  const AvailabilityChanged(this.commandId, this.availability);

  final String commandId;
  final Availability availability;
}

/// A listed command's status changed.
@model
final class CommandStatusChanged extends CommandSessionInput {
  const CommandStatusChanged(this.commandId, this.status);

  final String commandId;
  final CommandStatus? status;
}

@model
final class InvokeSettled extends CommandSessionInput {
  const InvokeSettled(this.result);

  final CommandResult result;
}

/// The visible pane listed its content.
@model
final class PaneContentLoaded extends CommandSessionInput {
  const PaneContentLoaded(this.content);

  final PaneContent content;
}

/// The visible pane changed its status band.
@model
final class PaneStatusChanged extends CommandSessionInput {
  const PaneStatusChanged(this.status);

  final PaneStatus? status;
}

/// An action run on the pane with [frameId] finished.
@model
final class PaneActionSettled extends CommandSessionInput {
  const PaneActionSettled(this.frameId, this.result);

  final int frameId;
  final PaneActionResult result;
}

/// One of the visible pane's streams failed.
@model
final class PaneStreamFailed extends CommandSessionInput {
  const PaneStreamFailed(this.reason);

  final String reason;
}
