/// The built-in inference server in the palette: it starts with bestie,
/// loads models the way the user configured, and can be stopped or
/// restarted.
library;

export 'package:built_in_server_client/built_in_server_client.dart'
    show KvCacheType;

export 'src/built_in_server_config_keys.dart' show BuiltInServerConfigKeys;
export 'src/built_in_server_use_case.dart' show BuiltInServerUseCase;
