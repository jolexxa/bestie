import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox/sandbox.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

@model
final class SandboxConfigKeys {
  const SandboxConfigKeys({
    required this.sandboxAgentShell,
    required this.sandboxNetworkTier,
    required this.sandboxWriteGrants,
    required this.sandboxReadGrants,
  });

  factory SandboxConfigKeys.defaults() => SandboxConfigKeys(
    sandboxAgentShell: ConfigKey<bool>(
      id: 'app.sandbox_agent_shell',
      path: const ['app', 'sandboxAgentShell'],
      codec: ConfigCodecs.booleans,
      defaultValue: () => true,
      field: const BoolField(
        label: 'Confine Commands',
        description:
            "Run the agent's shell commands and edits inside the host OS "
            'sandbox. Changes apply to the next command or edit.',
      ),
    ),
    sandboxNetworkTier: ConfigKey<NetworkTier>(
      id: 'app.sandbox_network_tier',
      path: const ['app', 'sandboxNetworkTier'],
      codec: ConfigCodecs.enums(NetworkTier.values),
      defaultValue: () => NetworkTier.all,
      field: EnumField(
        label: 'Network Access',
        description:
            "What the agent's commands may reach. Loopback allows "
            'localhost only; unrestricted is the default.',
        options: () => NetworkTier.values,
        optionLabel: _networkTierLabel,
      ),
    ),
    sandboxReadGrants: ConfigKey<List<ReadGrant>>(
      id: 'app.sandbox_read_grants',
      path: const ['app', 'sandboxReadGrants'],
      codec: const ConfigCodec(decode: _decodeReads, encode: _encodeReads),
      defaultValue: () => const [],
      field: const OpaqueField(
        label: 'Read grants',
        description:
            'Files and directories available for reading and execution.',
      ),
    ),
    sandboxWriteGrants: ConfigKey<List<String>>(
      id: 'app.sandbox_write_grants',
      path: const ['app', 'sandboxWriteGrants'],
      codec: ConfigCodecs.stringLists,
      defaultValue: () => const [],
      field: const ListField(
        label: 'Write Grants',
        description:
            'Folders beyond the workspace the agent may write to, one per '
            'line.',
      ),
    ),
  );

  /// Whether the agent's programs run confined by the host sandbox.
  final ConfigKey<bool> sandboxAgentShell;

  /// The network tier the agent's programs run under.
  final ConfigKey<NetworkTier> sandboxNetworkTier;

  /// Directories beyond the workspace the user has allowed the agent's
  /// programs to write to, kept out of the config overlay.
  final ConfigKey<List<String>> sandboxWriteGrants;

  final ConfigKey<List<ReadGrant>> sandboxReadGrants;

  bool affectedBy(ConfigChange change) =>
      change.containsKey(sandboxAgentShell) ||
      change.containsKey(sandboxNetworkTier) ||
      change.containsKey(sandboxWriteGrants) ||
      change.containsKey(sandboxReadGrants);
}

String _networkTierLabel(NetworkTier tier) => switch (tier) {
  NetworkTier.local => 'Loopback only',
  NetworkTier.none => 'No network',
  NetworkTier.all => 'Unrestricted',
};

List<ReadGrant>? _decodeReads(Object? raw) {
  if (raw is! List) return null;
  final result = <ReadGrant>[];
  for (final item in raw) {
    if (item case {
      'path': final String path,
      'kind': final String name,
    } when item.length == 2 && path.isNotEmpty) {
      final kind = TargetKind.values.asNameMap()[name];
      if (kind != null) result.add(ReadGrant(path, kind));
    }
  }
  return result;
}

Object? _encodeReads(List<ReadGrant>? grants) => grants
    ?.map((grant) => {'path': grant.path, 'kind': grant.kind.name})
    .toList();
