import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:intentions/intentions.dart';

/// Inputs to the shell call logic block.
@model
sealed class ShellCallInput {
  const ShellCallInput();
}

/// The use case published what this call has to show of its shell.
@model
final class AttachmentPublished extends ShellCallInput {
  const AttachmentPublished(this.attachment);

  final ShellCallAttachment attachment;
}
