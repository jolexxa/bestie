/// Owns the session lifecycle of the process sandbox.
library;

export 'src/approval_repository.dart';
export 'src/host_preparation.dart'
    show HostPreparation, HostPreparationFailed, HostPrepared, SandboxSetup;
export 'src/sandbox_plan.dart'
    show
        Confined,
        ConfinementDecision,
        ConfinementRefused,
        SandboxOff,
        SandboxPlan,
        SandboxPlanned,
        Unconfined;
export 'src/sandbox_platform_model.dart';
export 'src/sandbox_policy.dart';
export 'src/sandbox_read_policy.dart' show SandboxReadPolicy;
export 'src/sandbox_readiness.dart'
    show
        SandboxAwaitingInitialization,
        SandboxDisabled,
        SandboxInitializationFailed,
        SandboxInitializationSkipped,
        SandboxPreparingHost,
        SandboxProvisioning,
        SandboxReadiness,
        SandboxReady,
        SandboxSettled;
export 'src/sandbox_repository.dart'
    show CommandContext, SandboxRepository, SandboxStatus;
export 'src/sandbox_repository_for_windows.dart'
    show SandboxRepositoryForWindows;
export 'src/sandbox_targets.dart';
