import 'dart:async';
import 'dart:convert';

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
final class McpTool {
  const McpTool(this.name, this.description, this.schema);
  final String name;
  final String description;
  final Map<String, Object?> schema;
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
  const McpFailed(this.message);
  final String message;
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
  BestieMcpClient(this._client, this._transport);

  factory BestieMcpClient.forServer(
    McpServer server, {
    required String cwd,
    required String version,
    required Map<String, String> environment,
  }) => BestieMcpClient(
    sdk.McpClient(sdk.Implementation(name: 'bestie', version: version)),
    switch (server.transport) {
      McpStdio(:final command, :final args, environment: final overrides) =>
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
    },
  );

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
      return result.isError ? McpFailed(output) : McpSucceeded(output);
    } on Object catch (error) {
      if (error is sdk.McpError) return McpFailed(error.message);
      return McpFailed('MCP call failed (${error.runtimeType}).');
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      await _client.close();
    } finally {
      await _transport.close();
    }
  }
}
