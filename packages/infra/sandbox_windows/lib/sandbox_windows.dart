/// The Windows implementation of bestie's sandbox contract.
library;

export 'package:process_host_windows/process_host_windows.dart'
    show WindowsSandbox;

export 'src/ancestor_grant_helper.dart'
    show SandboxAncestorGrant, grantSandboxAncestorsFlag, parentCapabilityName;
export 'src/provision_protocol.dart'
    show PlanGrant, ProvisionPlan, SharedPermission, WindowsAccess;
export 'src/sandbox_windows.dart'
    show
        AncestorAttributesGranted,
        AncestorAttributesMissing,
        AncestorGrantDeclined,
        AncestorGrantFailed,
        AncestorGrantOutcome,
        AncestorInspection,
        AncestorInspectionFailed,
        AncestorsGranted,
        Reversal,
        ReversalFailed,
        ReversalSucceeded,
        SandboxWindows;
export 'src/sandbox_worker.dart'
    show
        SandboxWorker,
        SandboxWorkerCreateFailed,
        SandboxWorkerCreateResult,
        SandboxWorkerCreateSucceeded,
        Win32SandboxWorker;
