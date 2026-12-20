import 'package:intentions/intentions.dart';
import 'package:mcp_client/mcp_client.dart';

export 'package:mcp_client/mcp_client.dart'
    show McpCancellation, McpFailed, McpResult, McpSucceeded, McpTool;

@model
sealed class McpConnection {
  const McpConnection();
}

@model
final class McpConnected extends McpConnection {
  const McpConnected(this.tools);
  final Map<String, McpTool> tools;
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
  final McpStdioClient _client;
  Map<String, McpTool> _tools = const {};

  static final _unsafe = RegExp('[^a-zA-Z0-9_-]');

  Future<McpConnection> connect() async {
    final result = await _client.discover();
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
    return McpConnected(_tools);
  }

  Future<McpResult> invoke(
    String name,
    Map<String, Object?> arguments,
    McpCancellation cancel,
  ) {
    final tool = _tools[name];
    if (tool == null) return Future.value(McpFailed('Unknown MCP tool: $name'));
    return _client.invoke(tool.name, arguments, cancel);
  }

  Future<void> dispose() {
    _tools = const {};
    return _client.close();
  }
}
