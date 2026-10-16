import 'package:intentions/intentions.dart';

/// Outputs produced by the shell call logic block.
@model
sealed class ShellCallOutput {
  const ShellCallOutput();
}

/// The attached shell changed — rebuild around it.
@model
final class AttachmentChanged extends ShellCallOutput {
  const AttachmentChanged();
}
