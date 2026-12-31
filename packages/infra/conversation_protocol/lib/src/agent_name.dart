import 'package:intentions/intentions.dart';

/// What an agent is called: its speaker label and the handle other agents
/// reach it by. Up to six capitals, digits, `_` or `-`, led by a letter.
@model
extension type const AgentName(String value) implements String {
  /// Reads [text] as a name, ignoring case and surrounding space.
  static AgentNameParse parse(String text) {
    final name = AgentName(text.trim().toUpperCase());
    if (!_shape.hasMatch(name)) {
      return const AgentNameRejected(
        'Agent names are 1 to $maxLength letters, digits, _ or -, '
        'starting with a letter.',
      );
    }
    return AgentNameAccepted(name);
  }

  static const int maxLength = 6;
  static final RegExp _shape = RegExp('^[A-Z][A-Z0-9_-]{0,${maxLength - 1}}\$');
}

/// The app's main agent.
const AgentName primaryAgentName = AgentName('BESTIE');

const AgentName voiceAgentName = AgentName('VOICE');

/// Names the chat already speaks as, so no agent can take them.
const Set<AgentName> reservedAgentNames = {
  primaryAgentName,
  voiceAgentName,
  AgentName('YOU'),
  AgentName('SYSTEM'),
};

/// Outcome of reading a name.
@model
sealed class AgentNameParse {
  const AgentNameParse();
}

@model
final class AgentNameAccepted extends AgentNameParse {
  const AgentNameAccepted(this.name);

  final AgentName name;
}

@model
final class AgentNameRejected extends AgentNameParse {
  const AgentNameRejected(this.reason);

  final String reason;
}
