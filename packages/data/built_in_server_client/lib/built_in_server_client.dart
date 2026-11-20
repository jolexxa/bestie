/// Finds or starts bestie's built-in inference server, holds its owner
/// session, and serves its models as the `local` provider.
library;

export 'package:local_server_protocol/local_server_protocol.dart'
    show KvCacheType;
export 'package:server_lifecycle/server_lifecycle.dart'
    show ServerSpawner, SupervisedServerSpawner;

export 'src/built_in_server_client.dart' show BuiltInServerClient;
export 'src/models/built_in_server_connection.dart'
    show
        BuiltInServerAttached,
        BuiltInServerAttaching,
        BuiltInServerBusy,
        BuiltInServerConnection,
        BuiltInServerDisconnected,
        BuiltInServerSpawnFailed,
        BuiltInServerVersionMismatch;
export 'src/models/built_in_server_launch.dart' show BuiltInServerLaunch;
export 'src/models/disconnect_cause.dart'
    show
        AttachFailed,
        DisconnectCause,
        NotYetAttached,
        ServerDisappeared,
        ServerExited,
        ServerStopping,
        SessionReleased;
export 'src/models/model_load_options.dart' show ModelLoadOptions;
