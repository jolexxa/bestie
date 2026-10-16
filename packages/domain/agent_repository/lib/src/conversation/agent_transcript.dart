import 'package:agent_repository/src/conversation/conversation_entry.dart';
import 'package:agent_repository/src/message/timeline_item.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// A read-only view of one agent's history within a conversation: the
/// persisted append-only entry log, plus the two views derived from it — a
/// token-stable transcript for the agent and a timeline for the chat list.
///
/// Reading history is everyone's business; changing it is not. Mutation and
/// persistence live together behind `AgentJournal`, which the repository owns
/// and nothing above it can name.
@model
abstract interface class AgentTranscript {
  /// The conversation this agent belongs to. Shared with every other agent in
  /// it, including the one that spawned this agent.
  String get conversationId;

  /// Which agent of that conversation this is.
  String get agentId;

  /// Where the app was running when the conversation began.
  String get workingDirectory;

  DateTime get createdAt;

  DateTime get updatedAt;

  /// The persisted entry collection.
  List<ConversationEntry> get entries;

  /// Token-stable transcript fed to `AgentRuntime.startPrimary`.
  Transcript get transcript;

  /// Committed chat rows for the view.
  List<TimelineItem> get timeline;

  /// Whether anything has been committed yet.
  bool get isEmpty;

  /// Whether anything since the last compaction could be folded away.
  bool get hasFoldableHistory;

  /// The text of the user message entry [entryId], or null when no user
  /// message carries that id.
  String? userMessageText(String entryId);
}

/// The tool calls an agent has made, read off its transcript.
extension TranscriptCalls on AgentTranscript {
  /// Ids of the calls to [toolName] so far, newest first.
  List<String> toolCallIds({required String toolName}) => [
    for (final entry in transcript.entries.reversed)
      for (final block in entry.toolCallBlocks.toList().reversed)
        if (block.toolCall.name == toolName) block.toolCall.id,
  ];

  /// Ids of the calls that left a text record, newest first.
  List<String> recordedCallIds() => [
    for (final entry in transcript.entries.reversed)
      for (final block in entry.toolResponseBlocks.toList().reversed)
        if (block.response.contributions.any(_isRecord)) block.response.callId,
  ];

  static bool _isRecord(Contribution contribution) =>
      contribution is RecordContribution;
}
