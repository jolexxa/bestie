import 'package:intentions/intentions.dart';

/// Outcome of sending one agent a message.
@model
sealed class SendResult {
  const SendResult();
}

/// The notice promised to the sender when a message is admitted.
@model
enum ReplyNotice { none, turnEnded }

/// The message waits in the recipient's queue for its next breakpoint, or
/// starts a turn when the recipient is at rest.
@model
final class Sent extends SendResult {
  const Sent({this.notice = ReplyNotice.none});

  final ReplyNotice notice;
}

/// No agent in this app goes by that id.
@model
final class NoSuchAgent extends SendResult {
  const NoSuchAgent();
}

/// The recipient's run is over, so nothing would ever read the message.
@model
final class AgentSettled extends SendResult {
  const AgentSettled();
}
