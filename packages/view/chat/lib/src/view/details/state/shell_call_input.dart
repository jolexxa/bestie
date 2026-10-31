import 'package:intentions/intentions.dart';
import 'package:shell_use_case/shell_use_case.dart';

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
