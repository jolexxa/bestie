import 'package:conversation_protocol/conversation_protocol.dart';

TranscriptEntry userTE(String text) => TranscriptEntry(
  id: TranscriptEntryId.v7(),
  role: Role.user,
  blocks: [TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text)],
);

TranscriptEntry asstTE(String text) => TranscriptEntry(
  id: TranscriptEntryId.v7(),
  role: Role.assistant,
  blocks: [TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text)],
);

var _eid = 0;
String nextEid() => 'e${_eid++}';

MessageEntry msgUser(String text, {int responseId = 1}) => MessageEntry(
  id: nextEid(),
  timestamp: DateTime.utc(2025),
  responseId: responseId,
  entry: userTE(text),
);

MessageEntry msgAsst(String text, {int responseId = 1}) => MessageEntry(
  id: nextEid(),
  timestamp: DateTime.utc(2025),
  responseId: responseId,
  entry: asstTE(text),
);

AgentSessionData data(
  List<ConversationEntry> entries, {
  String id = 'c-1',
  String agentId = primaryAgentSessionId,
}) => AgentSessionData(
  conversationId: id,
  agentId: agentId,
  workingDirectory: '/elsewhere',
  createdAt: DateTime.utc(2025),
  updatedAt: DateTime.utc(2025),
  entries: entries,
);
