import 'dart:convert';

import 'package:agent_repository/src/agent/agent_session_id.dart';
import 'package:agent_repository/src/conversation/agent_session_data.dart';
import 'package:agent_repository/src/conversation/conversation_summary.dart';
import 'package:conversation_layout/conversation_layout.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';

/// Persists conversations as a directory per conversation holding a directory
/// per agent. Sole owner of everything under the layout's directory.
@dataSource
class ConversationStore {
  ConversationStore({required this.layout, required this.fileSystem});

  final ConversationLayout layout;
  final FileSystem fileSystem;

  /// Writes [session], replacing what is there. The bytes land in a temporary
  /// file that is renamed over the real one, so a reader never sees a
  /// half-written session and a write that dies partway leaves the previous
  /// one intact.
  Future<void> save(AgentSessionData session) async {
    await fileSystem
        .directory(layout.agentDir(session.conversationId, session.agentId))
        .create(recursive: true);
    final path = layout.sessionFile(session.conversationId, session.agentId);
    final pending = fileSystem.file('$path$_pendingSuffix');
    await pending.writeAsString(jsonEncode(session.toMap()));
    await pending.rename(path);
  }

  Future<AgentSessionData?> load(
    String conversationId, {
    required String agentId,
  }) async {
    final file = fileSystem.file(layout.sessionFile(conversationId, agentId));
    if (!file.existsSync()) return null;
    final contents = await file.readAsString();
    final json = jsonDecode(contents) as Map<String, Object?>;
    return AgentSessionDataMapper.fromMap(json);
  }

  /// Every conversation with a readable primary session, in no particular
  /// order. Directories whose primary session is missing or unreadable are
  /// left out rather than failing the whole listing.
  Future<List<ConversationSummary>> summaries() async {
    final dir = fileSystem.directory(layout.conversationsDir);
    if (!dir.existsSync()) return const [];

    final summaries = <ConversationSummary>[];
    await for (final entity in dir.list()) {
      if (entity is! Directory) continue;
      final data = await _loadQuietly(entity.basename);
      if (data == null) continue;
      summaries.add(ConversationSummary.fromSessionData(data));
    }
    return summaries;
  }

  Future<AgentSessionData?> _loadQuietly(String conversationId) async {
    try {
      return await load(conversationId, agentId: primaryAgentSessionId);
    } on Object catch (_) {
      return null;
    }
  }

  /// Removes a conversation whole.
  Future<void> delete(String conversationId) async {
    final dir = fileSystem.directory(layout.conversationDir(conversationId));
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  /// Extension of the half-written file a [save] renames into place.
  static const _pendingSuffix = '.tmp';
}
