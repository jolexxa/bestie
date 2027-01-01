import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;
import 'package:tool_protocol/tool_protocol.dart' show ToolCallIdentity;

export 'package:tool_protocol/tool_protocol.dart' show ToolCallIdentity;

/// The directory shape under [conversationsDir]: a directory per
/// conversation holding a directory per agent, where each agent keeps what
/// it saves and one output file per tool call.
@model
final class ConversationLayout {
  const ConversationLayout({
    required this.conversationsDir,
    required p.Context path,
  }) : _path = path;

  /// The directory every conversation lives under.
  final String conversationsDir;

  final p.Context _path;

  String conversationDir(String conversationId) =>
      _path.join(conversationsDir, conversationId);

  String imagesDir(String conversationId) =>
      _path.join(conversationDir(conversationId), 'images');

  /// Each identifier occupies one path component on every platform.
  String toolOutput(ToolCallIdentity identity) => _path.join(
    conversationsDir,
    _component(identity.conversationId),
    'agents',
    _component(identity.agentId),
    _component(identity.responseId),
    'tools',
    _component(identity.callId),
    'output',
  );

  static String _component(String value) =>
      Uri.encodeComponent(value).replaceAll('.', '%2E');

  /// Whether [path] lies under [conversationsDir].
  bool contains(String path) => _path.isWithin(conversationsDir, path);
}
