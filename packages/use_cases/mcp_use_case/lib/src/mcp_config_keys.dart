import 'dart:convert';

import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';

@model
enum McpKind {
  stdio('Local process'),
  http('Streamable HTTP'),
  sse('Legacy SSE');

  const McpKind(this.label);
  final String label;
}

@model
final class McpConfigKeys {
  final servers = ConfigMapCollection(
    id: 'mcp.servers',
    path: const ['mcp', 'servers'],
  );
  final ConfigKey<String> name = _text(
    'name',
    'Server name',
    'Permanent tool prefix. Use letters, digits, dots, _ or -.',
  );
  final enabled = ConfigKey<bool>(
    id: 'mcp.enabled',
    path: const ['enabled'],
    codec: ConfigCodecs.booleans,
    defaultValue: () => false,
    field: const BoolField(
      label: 'Enabled',
      description: 'Connect at the next startup.',
    ),
  );
  final transport = ConfigKey<McpKind>(
    id: 'mcp.transport',
    path: const ['transport'],
    codec: ConfigCodecs.enums(McpKind.values),
    defaultValue: () => McpKind.stdio,
    field: EnumField(
      label: 'Transport',
      description: 'How Bestie connects to this server.',
      options: () => McpKind.values,
      optionLabel: (kind) => kind.label,
    ),
  );
  final ConfigKey<String> command = _text(
    'command',
    'Executable',
    'Run directly, without a shell.',
  );
  final args = ConfigKey<List<String>>(
    id: 'mcp.args',
    path: const ['args'],
    codec: ConfigCodecs.stringLists,
    defaultValue: () => const [],
    field: const OrderedTextField(
      label: 'Arguments',
      description:
          'One argument per entry. Keep secrets in environment variables.',
    ),
  );
  final ConfigKey<ConfigMap> env = _references(
    'env',
    'Environment',
    'CHILD_KEY=VARIABLE_NAME',
  );
  final ConfigKey<String> httpUrl = _url(McpKind.http);
  final ConfigKey<String> sseUrl = _url(McpKind.sse);
  final ConfigKey<ConfigMap> httpHeaders = _headers(McpKind.http);
  final ConfigKey<ConfigMap> sseHeaders = _headers(McpKind.sse);

  late final section = ConfigCollectionSection(
    heading: 'MCP servers',
    collection: servers,
    entryLabel: 'server',
    addLabel: 'Add server',
    addDescription: 'Changes take effect on restart.',
    creationFields: [name],
    fields: [enabled, transport],
    variants: ConfigVariants(transport, {
      McpKind.stdio: [command, args, env],
      McpKind.http: [httpUrl, httpHeaders],
      McpKind.sse: [sseUrl, sseHeaders],
    }),
    review: (draft) =>
        draft.read(enabled) && draft.read(transport) == McpKind.stdio
        ? jsonEncode([draft.read(command), ...draft.read(args)])
        : null,
  );

  static ConfigKey<String> _text(
    String key,
    String label,
    String description,
  ) => ConfigKey(
    id: 'mcp.$key',
    path: [key],
    codec: ConfigCodecs.strings,
    defaultValue: () => '',
    field: OpaqueField(label: label, description: description),
  );

  static ConfigKey<String> _url(McpKind kind) => ConfigKey(
    id: 'mcp.${kind.name}.url',
    path: const ['url'],
    codec: ConfigCodecs.strings,
    defaultValue: () => '',
    field: const UrlField(
      label: 'Server URL',
      description: 'Use HTTPS for remote credentials.',
    ),
  );

  static ConfigKey<ConfigMap> _headers(McpKind kind) => _references(
    '${kind.name}.headers',
    'Headers',
    'Header=VARIABLE_NAME · store the full header value in the variable.',
    headers: true,
  );

  static ConfigKey<ConfigMap> _references(
    String id,
    String label,
    String description, {
    bool headers = false,
  }) => ConfigKey(
    id: 'mcp.$id',
    path: [if (headers) 'headers' else 'env'],
    codec: ConfigCodecs.maps,
    defaultValue: () => const {},
    field: KeyValueField(
      label: label,
      description: description,
      caseSensitive: !headers,
      maskValues: false,
    ),
  );
}
