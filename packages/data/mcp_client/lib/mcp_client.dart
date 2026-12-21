import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:intentions/intentions.dart';
import 'package:mcp_dart/mcp_dart.dart' as sdk;

@model
final class McpServer {
  const McpServer(this.name, this.transport);
  final String name;
  final McpTransport transport;
  bool get valid =>
      name.trim().isNotEmpty &&
      name == name.trim() &&
      !RegExp(r'[\x00-\x1f]').hasMatch(name) &&
      transport.valid;
}

@model
sealed class McpTransport {
  const McpTransport();
  bool get valid;
}

@model
final class McpStdio extends McpTransport {
  McpStdio({
    required this.command,
    required List<String> args,
    required Map<String, String> environment,
  }) : args = List.unmodifiable(args),
       environment = Map.unmodifiable(environment);
  final String command;
  final List<String> args;
  final Map<String, String> environment;
  @override
  bool get valid =>
      command.trim().isNotEmpty &&
      !command.contains('\x00') &&
      !args.any((arg) => arg.contains('\x00')) &&
      environment.entries.every(
        (pair) =>
            pair.key.isNotEmpty &&
            !pair.key.contains(RegExp(r'[=\x00]')) &&
            !pair.value.contains('\x00'),
      );
}

@model
sealed class McpRemote extends McpTransport {
  McpRemote(this.url, Map<String, String> headers)
    : headers = Map.unmodifiable(headers);

  final String url;
  final Map<String, String> headers;

  static final _name = RegExp(r"^[A-Za-z0-9!#$%&'*+.^_|~\x60-]+$");
  static const _reserved = {
    'accept',
    'host',
    'connection',
    'content-length',
    'content-type',
    'transfer-encoding',
    'mcp-method',
    'mcp-name',
    'mcp-session-id',
    'mcp-protocol-version',
    'last-event-id',
  };

  @override
  bool get valid {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535 ||
        RegExp(r'[\s\\]').hasMatch(url)) {
      return false;
    }
    if (headers.isNotEmpty &&
        uri.scheme != 'https' &&
        !{'localhost', '127.0.0.1', '::1'}.contains(uri.host)) {
      return false;
    }
    final names = {..._reserved};
    return headers.entries.every(
      (pair) =>
          _name.hasMatch(pair.key) &&
          names.add(pair.key.toLowerCase()) &&
          !RegExp(r'[^\x20-\x7e]').hasMatch(pair.value),
    );
  }
}

@model
final class McpHttp extends McpRemote {
  McpHttp(super.url, super.headers);
}

@model
final class McpSse extends McpRemote {
  McpSse(super.url, super.headers);
}

@PartOf(BestieMcpClient)
final class _DirectClient extends http.BaseClient {
  _DirectClient(this._inner);
  final http.Client _inner;
  int? denied;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.followRedirects = false;
    final response = await _inner.send(request);
    if (response.statusCode == 401 || response.statusCode == 403) {
      denied = response.statusCode;
    }
    return response;
  }

  @override
  void close() => _inner.close();
}

@model
final class McpTool {
  const McpTool(this.name, this.description, this.schema, {this.meta});
  final String name;
  final String description;
  final Map<String, Object?> schema;
  final Map<String, Object?>? meta;
}

@model
sealed class McpDiscovery {
  const McpDiscovery();
}

@model
final class McpDiscovered extends McpDiscovery {
  const McpDiscovered(this.tools);
  final List<McpTool> tools;
}

@model
final class McpUnavailable extends McpDiscovery {
  const McpUnavailable(this.reason);
  final String reason;
}

@model
sealed class McpResult {
  const McpResult();
}

@model
final class McpSucceeded extends McpResult {
  const McpSucceeded(this.text);
  final String text;
}

@model
final class McpFailed extends McpResult {
  const McpFailed(this.message, {this.confirmed = true});
  final bool confirmed;
  final String message;
}

@model
final class McpOutcomeUnknown extends McpResult {
  const McpOutcomeUnknown();
}

@model
final class McpInvocation {
  const McpInvocation(this.result, this.cancel);

  final Future<McpResult> result;
  final void Function() cancel;
}

/// One negotiated connection and its owned transport.
@dataSource
class BestieMcpClient {
  BestieMcpClient(
    this._client,
    this._transport, {
    Iterable<String> privateValues = const [],
  }) : _privateValues = privateValues,
       _network = null;
  BestieMcpClient._remote(
    this._client,
    this._transport,
    this._network,
    this._privateValues,
  );

  factory BestieMcpClient.forServer(
    McpServer server, {
    required String cwd,
    required String version,
    required Map<String, String> environment,
  }) {
    sdk.silenceMcpLogs();
    final client = sdk.McpClient(
      sdk.Implementation(name: 'bestie', version: version),
      options: server.transport is McpSse
          ? const sdk.McpClientOptions(protocol: sdk.McpProtocol.legacy)
          : null,
    );
    switch (server.transport) {
      case McpStdio(:final command, :final args, environment: final overrides):
        return BestieMcpClient(
          client,
          sdk.StdioClientTransport(
            sdk.StdioServerParameters(
              command: command,
              args: args,
              workingDirectory: cwd,
              restartOnUnexpectedExit: false,
              includeParentEnvironment: false,
              environment: {...environment, ...overrides},
            ),
          ),
          privateValues: overrides.values,
        );
      case final McpRemote remote:
        final network = _DirectClient(http.Client());
        final uri = Uri.parse(remote.url);
        final transport = http.runWithClient<sdk.Transport>(
          () => switch (remote) {
            // ACP explicitly selects the legacy SSE transport.
            // ignore: deprecated_member_use
            McpSse(:final headers) => sdk.SseClientTransport(
              uri,
              // Supply the same static headers for the stream and each POST.
              // ignore: deprecated_member_use
              opts: sdk.SseClientTransportOptions(headers: headers),
            ),
            McpHttp(:final headers) => sdk.StreamableHttpClientTransport(
              uri,
              opts: sdk.StreamableHttpClientTransportOptions(
                requestInit: {'headers': headers},
              ),
            ),
          },
          () => network,
        );
        return BestieMcpClient._remote(client, transport, network, [
          for (final header in remote.headers.entries) ...[
            header.value,
            if (header.key.toLowerCase() == 'authorization')
              header.value.split(' ').last,
          ],
        ]);
    }
  }

  final Iterable<String> _privateValues;
  final _DirectClient? _network;
  final sdk.McpClient _client;
  final sdk.Transport _transport;
  Future<void>? _closing;

  Future<McpDiscovery> discover() async {
    try {
      await _client.connect(_transport).timeout(const Duration(seconds: 30));
      if (_client.getServerCapabilities()?.tools == null) {
        return const McpDiscovered([]);
      }
      final tools = <McpTool>[];
      final seen = <String>{};
      String? cursor;
      do {
        final page = await _client.listTools(
          params: sdk.ListToolsRequest(cursor: cursor),
        );
        for (final tool in page.tools) {
          tools.add(
            McpTool(
              tool.name,
              tool.description ?? tool.name,
              tool.inputSchema.toJson(),
              meta: tool.meta,
            ),
          );
        }
        cursor = page.nextCursor;
        if (cursor != null && !seen.add(cursor)) {
          return const McpUnavailable('Repeated tool listing cursor.');
        }
      } while (cursor != null);
      return McpDiscovered(List.unmodifiable(tools));
    } on TimeoutException {
      return const McpUnavailable('MCP server timed out.');
    } on Object catch (error) {
      final denied = _network?.denied;
      if (denied != null) {
        return McpUnavailable(
          'MCP access denied (HTTP $denied). Check credentials.',
        );
      }
      return McpUnavailable('Could not discover tools (${error.runtimeType}).');
    }
  }

  McpInvocation invoke(String name, Map<String, Object?> arguments) {
    final controller = sdk.BasicAbortController();
    return McpInvocation(
      _invoke(name, arguments, controller.signal),
      controller.abort,
    );
  }

  Future<McpResult> _invoke(
    String name,
    Map<String, Object?> arguments,
    sdk.AbortSignal signal,
  ) async {
    try {
      final result = await _client.callTool(
        sdk.CallToolRequest(name: name, arguments: arguments),
        options: sdk.RequestOptions(signal: signal),
      );
      final output = [
        for (final content in result.content)
          if (content is sdk.TextContent)
            content.text
          else
            jsonEncode(content.toJson()),
        if (result.hasStructuredContent)
          jsonEncode(result.structuredContentJson),
      ].join('\n');
      if (!result.isError) return McpSucceeded(output);
      if (_privateValues.any(
        (value) => value.isNotEmpty && output.contains(value),
      )) {
        return const McpFailed(
          'MCP error hidden because it contained private settings.',
        );
      }
      return McpFailed(output);
    } on Object catch (error) {
      if (_network != null) return const McpOutcomeUnknown();
      return McpFailed(
        'MCP call failed (${error.runtimeType}).',
        confirmed: false,
      );
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      if (_transport case final sdk.StreamableHttpClientTransport transport) {
        try {
          await transport.terminateSession().timeout(
            const Duration(seconds: 2),
          );
        } on Object {
          // A disconnected endpoint may no longer accept session deletion.
        }
      }
      await _client.close();
    } finally {
      await _transport.close();
    }
  }
}
