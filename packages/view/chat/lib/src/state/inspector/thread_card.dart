import 'package:intentions/intentions.dart';

/// One row of a turn view's thread, in order: the excerpt of the face's
/// message, then or after the steps.
@model
sealed class ThreadCard {
  const ThreadCard(this.itemIndex);

  /// The timeline row the card stands for.
  final int itemIndex;
}

/// The prompt that opened the turn, excerpted.
@model
final class PromptExcerptCard extends ThreadCard {
  const PromptExcerptCard(super.itemIndex);
}

/// A step the agent took: reasoning, a tool call, a job, a marker.
@model
final class StepCard extends ThreadCard {
  const StepCard(super.itemIndex);
}

/// The reply the turn ended on, excerpted.
@model
final class ReplyExcerptCard extends ThreadCard {
  const ReplyExcerptCard(super.itemIndex);
}
