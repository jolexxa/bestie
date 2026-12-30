import 'package:sandbox_repository/sandbox_repository.dart';

enum SandboxSetupAction {
  initialize(
    'Set up sandbox',
    'Start or retry sandbox setup in the background',
  ),
  skip('Skip sandbox setup', 'Leave sandboxed tools unavailable until setup');

  const SandboxSetupAction(this.title, this.description);
  final String title;
  final String description;
}

extension SandboxSetupChoices on SandboxReadiness {
  List<SandboxSetupAction> get setupActions => switch (this) {
    SandboxAwaitingInitialization() => SandboxSetupAction.values,
    SandboxInitializationSkipped() ||
    SandboxInitializationFailed() => const [SandboxSetupAction.initialize],
    SandboxPreparingHost() ||
    SandboxProvisioning() ||
    SandboxReady() ||
    SandboxDisabled() => const [],
  };
}
