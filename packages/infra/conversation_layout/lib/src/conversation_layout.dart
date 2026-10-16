import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;

/// The directory shape under [conversationsDir]: a directory per
/// conversation holding a directory per agent, where each agent keeps its
/// session file and one output file per tool call.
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

  String agentDir(String conversationId, String agentId) =>
      _path.join(conversationDir(conversationId), agentId);

  /// Where an agent's session is saved.
  String sessionFile(String conversationId, String agentId) =>
      _path.join(agentDir(conversationId, agentId), _sessionFileName);

  /// Where the call [callId] of [agentId] in [conversationId] may write.
  String toolOutput({
    required String conversationId,
    required String agentId,
    required String callId,
  }) => _path.join(agentDir(conversationId, agentId), _toolsDirName, callId);

  /// Whether [path] lies under [conversationsDir].
  bool contains(String path) => _path.isWithin(conversationsDir, path);

  static const _sessionFileName = 'session.json';
  static const _toolsDirName = 'tools';
}
