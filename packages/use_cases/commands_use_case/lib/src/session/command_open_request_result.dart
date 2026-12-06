import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/src/commands_use_case.dart';
import 'package:intentions/intentions.dart';

/// The outcome filled in while handling a direct-open request.
@model
@PartOf(CommandsUseCase)
final class CommandOpenRequestResult {
  CommandOpenResult value = const CommandOpenRejected(
    CommandOpenFailure.sessionAlreadyOpen,
  );
}
