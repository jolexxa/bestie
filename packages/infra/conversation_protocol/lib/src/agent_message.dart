import 'package:conversation_protocol/src/agent_name.dart';
import 'package:conversation_protocol/src/agent_session_id.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'agent_message.mapper.dart';

/// Something one agent tells another.
@model
@MappableClass()
final class AgentMessage with AgentMessageMappable {
  const AgentMessage({
    required this.from,
    required this.name,
    required this.body,
    this.assignmentId,
  });

  /// The sender's session.
  final AgentSessionId from;

  final String? assignmentId;

  final AgentName name;

  final MessageBody body;
}

/// What an [AgentMessage] says.
@model
@MappableClass(discriminatorKey: 'type')
sealed class MessageBody with MessageBodyMappable {
  const MessageBody();

  /// The words the recipient reads.
  String get text;

  /// Extra attributes on the message's tag, each led by a space.
  String get attributes;
}

/// Words the sender chose.
@model
@MappableClass(discriminatorValue: 'text')
final class TextBody extends MessageBody with TextBodyMappable {
  const TextBody(this.text);

  @override
  final String text;

  @override
  String get attributes => '';
}

/// The sender's run is over.
@model
@MappableClass(discriminatorValue: 'settled')
final class SettledBody extends MessageBody with SettledBodyMappable {
  const SettledBody(this.outcome);

  final RunOutcome outcome;

  @override
  String get text => outcome.text;

  @override
  String get attributes => ' status="${outcome.status}"';
}

/// How an agent's run ended.
@model
@MappableClass(discriminatorKey: 'type')
sealed class RunOutcome with RunOutcomeMappable {
  const RunOutcome();

  String get status;
  String get text;
}

@model
@MappableClass(discriminatorValue: 'finished')
final class RunFinished extends RunOutcome with RunFinishedMappable {
  const RunFinished({required this.tokens});

  /// Tokens in the agent's final answer.
  final int tokens;

  @override
  String get status => 'finished';

  @override
  String get text =>
      tokens == 0 ? 'Finished with no output.' : 'Finished: $tokens tokens.';
}

@model
@MappableClass(discriminatorValue: 'failed')
final class RunFailed extends RunOutcome with RunFailedMappable {
  const RunFailed({required this.summary});

  final String summary;

  @override
  String get status => 'failed';

  @override
  String get text => 'Failed: $summary';
}

@model
@MappableClass(discriminatorValue: 'stopped')
final class RunStopped extends RunOutcome with RunStoppedMappable {
  const RunStopped();

  @override
  String get status => 'stopped';

  @override
  String get text => 'Stopped.';
}

const agentMessagePreamble =
    '<!-- Automated agent message, not from the user. -->';

/// Renders a coalesced batch of messages as one unsolicited user message.
String composeAgentMessageText(List<AgentMessage> messages) {
  final buffer = StringBuffer(agentMessagePreamble);
  for (final message in messages) {
    buffer
      ..write('\n\n<agent_message from="${message.name}"')
      ..write(
        message.assignmentId == null
            ? ''
            : ' assignment="${message.assignmentId}"',
      )
      ..write('${message.body.attributes}>\n')
      ..write(message.body.text)
      ..write('\n</agent_message>');
  }
  return buffer.toString();
}
