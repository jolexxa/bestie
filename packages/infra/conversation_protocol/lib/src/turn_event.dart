import 'package:conversation_protocol/src/turn_failure.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Ordered public output of a conversation, including locally ended turns.
@model
sealed class TurnEvent {
  const TurnEvent();
}

@model
final class TurnText extends TurnEvent {
  const TurnText(this.text);
  final String text;
}

@model
final class TurnCall extends TurnEvent {
  const TurnCall(this.call);
  final ToolCall call;
}

@model
final class TurnToolProgress extends TurnEvent {
  const TurnToolProgress(this.callId, this.update);
  final String callId;
  final JobProgress update;
}

@model
final class TurnReply extends TurnEvent {
  const TurnReply(this.response);
  final ToolCallResponse response;
}

@model
sealed class TurnEnded extends TurnEvent {
  const TurnEnded();
}

@model
final class TurnFinished extends TurnEnded {
  const TurnFinished();
}

@model
final class TurnStopped extends TurnEnded {
  const TurnStopped();
}

@model
final class TurnErrored extends TurnEnded {
  const TurnErrored(this.failure);
  final TurnFailure failure;
}
