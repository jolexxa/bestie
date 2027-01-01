/// The wire contract between bestie and its local inference server.
library;

export 'package:model_profiles/model_profiles.dart' show ModelProfileId;
export 'package:server_lifecycle/server_lifecycle.dart'
    show
        HealthResponse,
        HealthResponseMapper,
        ServerExitCode,
        ServerLockFile,
        ServerLockFileMapper,
        ServerStopReason,
        ServerStopReasonMapper,
        ServerStopReasonMapperExtension;

export 'src/bestie_routes.dart'
    show
        bestieAgentHeader,
        bestieAgentPath,
        bestieChatTemplateKwargsField,
        bestieCompactionRatioField,
        bestieEffectiveLimitField,
        bestieEnableThinkingKey,
        bestieGpuLaunchLock,
        bestieGpuPath,
        bestieHealthPath,
        bestieImageIndexField,
        bestieImageIssueField,
        bestieMeasurePath,
        bestieModelPath,
        bestieOwnerHeader,
        bestieOwnerPidHeader,
        bestiePromptTokensField,
        bestieProtocolVersion,
        bestieReturnProgressField,
        bestieSessionPath,
        bestieTimingsPerTokenField;
export 'src/bestie_server.dart'
    show bestieServerBusyMessage, bestieServerExitMessage, bestieServerName;
export 'src/image_content.dart';
export 'src/models/agent_lease.dart'
    show
        AgentInsufficientClaim,
        AgentLeaseKind,
        AgentNoCapacity,
        AgentOpenRequest,
        AgentOpenRequestMapper,
        AgentOpenResult,
        AgentOpenResultMapper,
        AgentOpened;
export 'src/models/bestie_model_list.dart'
    show BestieModel, BestieModelFacts, BestieModelList, BestieModelListMapper;
export 'src/models/bestie_server_exit_code.dart' show BestieServerExitCode;
export 'src/models/gpu_reservation.dart';
export 'src/models/index_publication.dart';
export 'src/models/kv_cache_type.dart' show KvCacheType, KvCacheTypeMapper;
export 'src/models/model_index.dart'
    show
        IndexedFile,
        IndexedProjector,
        LocalLoadIdentity,
        ModelDownloaded,
        ModelIndex,
        ModelIndexDecodeResult,
        ModelIndexDecoded,
        ModelIndexEntry,
        ModelIndexEntryMapper,
        ModelIndexMapper,
        ModelIndexUndecodable,
        ModelProvenance,
        ModelSamplingDefaults,
        ModelScanned,
        ProjectorIdentity;
export 'src/models/model_reasoning.dart'
    show
        ModelReasoning,
        ModelReasoningAlways,
        ModelReasoningEfforts,
        ModelReasoningNone,
        ModelReasoningToggle;
export 'src/models/model_status.dart'
    show
        ModelFailed,
        ModelFitting,
        ModelLoadRequest,
        ModelLoadRequestMapper,
        ModelLoading,
        ModelReady,
        ModelStatus,
        ModelStatusMapper,
        ModelUnloaded,
        ProjectorPlacement;
export 'src/models/server_error.dart'
    show ServerBusy, ServerError, ServerErrorMapper;
export 'src/models/session_event.dart'
    show
        ModelStatusEvent,
        PoolAgent,
        PoolSnapshotEvent,
        SessionClosing,
        SessionEvent,
        SessionEventMapper,
        SessionOpened;
