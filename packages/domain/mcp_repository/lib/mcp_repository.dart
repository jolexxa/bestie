import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:mcp_client/mcp_client.dart';

export 'package:mcp_client/mcp_client.dart'
    show
        McpFailed,
        McpHttp,
        McpInvocation,
        McpOutcomeUnknown,
        McpRemote,
        McpResult,
        McpServer,
        McpSse,
        McpStdio,
        McpSucceeded,
        McpTool;

@model
sealed class McpConnection {
  const McpConnection();
}

@model
final class McpConnected extends McpConnection {
  const McpConnected();
}

@model
final class McpConnectionCancelled extends McpConnection {
  const McpConnectionCancelled();
}

@model
final class McpConnectionFailed extends McpConnection {
  const McpConnectionFailed(this.reason);
  final String reason;
}

/// Binds a model-visible name to exactly one server tool for the session.
@repository
class McpRepository {
  McpRepository(this.server, this._client);
  final String server;
  final BestieMcpClient _client;
  final _closed = Completer<void>();
  Future<void>? _closing;
  Future<McpConnection>? _opening;
  Map<String, McpTool> get tools => _tools;
  Map<String, McpTool> _tools = const {};

  static final _unsafe = RegExp('[^a-zA-Z0-9_-]');

  static const _disconnected = McpConnectionCancelled();

  Future<McpConnection> connect({Future<void>? cancelled}) {
    if (_closed.isCompleted) return Future.value(_disconnected);
    return _opening ??= _discover(cancelled);
  }

  Future<McpConnection> _discover(Future<void>? cancelled) async {
    final result = await Future.any<McpDiscovery?>([
      _client.discover(),
      _closed.future.then((_) => null),
      if (cancelled != null) cancelled.then((_) => null),
    ]);
    if (result == null || _closed.isCompleted) return _disconnected;
    if (result is McpUnavailable) return McpConnectionFailed(result.reason);
    final discovered = <String, McpTool>{};
    for (final tool in (result as McpDiscovered).tools) {
      final qualified = 'mcp__${server}__${tool.name}'.replaceAll(_unsafe, '_');
      final name = qualified.length > 64
          ? qualified.substring(0, 64)
          : qualified;
      if (tool.name.isEmpty || discovered.containsKey(name)) {
        return McpConnectionFailed('Invalid or duplicate MCP tool: $name');
      }
      discovered[name] = tool;
    }
    _tools = Map.unmodifiable(discovered);
    return const McpConnected();
  }

  McpInvocation invoke(String name, Map<String, Object?> arguments) {
    final tool = _tools[name];
    if (tool == null) {
      return McpInvocation(
        Future.value(McpFailed('Unknown MCP tool: $name')),
        () {},
      );
    }
    return _client.invoke(tool.name, arguments);
  }

  Future<void> dispose() => _closing ??= _dispose();

  Future<void> _dispose() {
    _closed.complete();
    _tools = const {};
    return _client.close();
  }
}
