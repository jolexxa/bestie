import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Carries the name of the agent whose timeline is shown, which its own rows
/// are labelled with.
@view
class SpeakerScope extends InheritedComponent {
  const SpeakerScope({required this.name, required super.child, super.key});

  final AgentName name;

  /// The viewed agent's name, or the primary's where no scope was installed.
  static AgentName of(BuildContext context) =>
      context.dependOnInheritedComponentOfExactType<SpeakerScope>()?.name ??
      primaryAgentName;

  @override
  bool updateShouldNotify(SpeakerScope oldComponent) =>
      oldComponent.name != name;
}
