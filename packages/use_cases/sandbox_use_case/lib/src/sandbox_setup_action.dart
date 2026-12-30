import 'package:sandbox_repository/sandbox_repository.dart';

enum SandboxSetupAction {
  initialize(
    'Set up sandbox (standard)',
    'Without admin setup, some common commands and runtimes may fail.',
  ),
  initializeWithParentAccess(
    'Set up sandbox with parent access (UAC)',
    'Allow reading parent folder attributes for tools such as Node.js. '
        'This permission persists across sessions.',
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
    SandboxInitializationFailed(canRequestParentAccess: true) => const [
      SandboxSetupAction.initialize,
      SandboxSetupAction.initializeWithParentAccess,
    ],
    SandboxInitializationFailed() => const [SandboxSetupAction.initialize],
    SandboxPreparingHost() ||
    SandboxProvisioning() ||
    SandboxReady() ||
    SandboxDisabled() => const [],
  };
}
