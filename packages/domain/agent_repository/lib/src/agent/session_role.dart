import 'package:agent_repository/src/agent/watch_event.dart';
import 'package:intentions/intentions.dart';

/// What the chat may offer for a participant, independently of its phase.
@model
enum SessionCapabilities {
  primary,
  participant,
  observer;

  bool get canSubmit => this != observer;
  bool get canInterrupt => this != observer;
  bool get canRewind => this == primary;
  bool get showsSandbox => this == primary;
}

/// Permissions between authenticated sessions. The chat gets only the
/// capabilities a user can exercise while looking at that session.
@model
enum SessionRole {
  primary(SessionCapabilities.primary),
  worker(SessionCapabilities.observer),
  voice(SessionCapabilities.participant);

  const SessionRole(this.capabilities);
  final SessionCapabilities capabilities;

  bool canMessage(SessionRole target) => switch (this) {
    primary => target != primary,
    worker => target != voice,
    voice => target == primary,
  };

  bool canRead(SessionRole target) => switch (this) {
    primary => target == worker,
    worker => false,
    voice => target == primary,
  };

  bool canWatch(SessionRole target, WatchEvent event) =>
      canRead(target) ||
      (this == voice && target == worker && event == WatchEvent.agent);
}
