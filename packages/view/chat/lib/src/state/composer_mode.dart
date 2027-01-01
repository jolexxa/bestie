import 'package:agent_repository/agent_repository.dart' show RewindConfirmation;
import 'package:intentions/intentions.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// What the composer slot shows.
@model
sealed class ComposerMode {
  const ComposerMode();
}

/// The text field: the user may type and send.
@model
final class Composing extends ComposerMode {
  const Composing();
}

/// Nothing: the agent at hand is read-only.
@model
final class ReadOnlyComposer extends ComposerMode {
  const ReadOnlyComposer();
}

/// The rewind hint: the user is picking a message to cut back to.
@model
final class RewindingComposer extends ComposerMode {
  const RewindingComposer([this.confirmation]);

  final RewindConfirmation? confirmation;
}

/// The approval prompt: an agent asks to write under a directory and
/// the user answers.
@model
final class ApprovalPrompt extends ComposerMode {
  const ApprovalPrompt(this.request);

  final ApprovalRequest request;
}
