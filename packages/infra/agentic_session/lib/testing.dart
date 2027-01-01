/// Session and event fixtures for tests of session consumers.
library;

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Shared compaction prompt content for session/repository tests.
const testCompactionPromptContent = CompactionPromptContent(
  instruction: 'summarize',
  prefill: '## Goal\n',
  format: 'use this format',
);

/// What an agent is offered.
ToolDefinitions offering([List<ToolDefinition> definitions = const []]) =>
    ToolDefinitions(definitions);

const agentHandle = AgentHandle(id: 'primary', kind: AgentKind.primary);
const subagentHandle = AgentHandle(id: 'subagent', kind: AgentKind.subagent);

Transcript emptyTranscript() =>
    Transcript(id: TranscriptId.v7(), revision: 1, entries: const []);

Transcript ts(List<TranscriptEntry> entries) => Transcript(
  id: TranscriptId.v7(),
  revision: entries.length,
  entries: entries,
);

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

TranscriptEntry toolCallTE(String callId, {String name = 'bash'}) =>
    TranscriptEntry(
      id: TranscriptEntryId.v7(),
      role: Role.assistant,
      blocks: [
        TranscriptToolCallBlock(
          id: TranscriptBlockId.v7(),
          stat: BlockStat(
            startedAt: DateTime.utc(2026),
            endedAt: DateTime.utc(2026),
          ),
          toolCall: ToolCallDefault(
            id: callId,
            name: name,
            arguments: const {},
          ),
        ),
      ],
    );

String nextEid() => TranscriptEntryId.v7().value.uuid;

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

JobReport jobReport(String callId) => JobReport(
  identity: ToolCallIdentity(
    conversationId: 'conversation',
    agentId: primaryAgentSessionId,
    responseId: 'r',
    callId: callId,
  ),
  toolName: 'bash',
  arguments: const {},
  outcome: const JobSucceeded('done'),
);

DeliveredJobReport deliveredReport(String callId) =>
    DeliveredJobReport.fromJobReport(jobReport(callId));

SessionRestored restoredSession({
  List<ConversationEntry> entries = const [],
  List<String> handoffs = const [],
  String id = '101',
  String agentId = primaryAgentSessionId,
  String directory = '/work',
}) {
  final positions = <PositionChanged>[];
  final created = DateTime.utc(2025);
  final operations = <HistoryOperation>[];
  if (handoffs.isNotEmpty) {
    final step = PositionChanged(
      id: nextEid(),
      previousId: null,
      agentId: agentId,
      responseId: 'r',
      calls: handoffs,
    );
    operations.addAll([
      step,
      for (final callId in handoffs)
        CallEvidence(
          id: nextEid(),
          agentId: agentId,
          stepId: step.id,
          response: ToolCallInBackground(
            callId: callId,
            toolName: 'bash',
            content: 'running',
          ),
        ),
    ]);
    positions.add(
      PositionChanged(
        id: nextEid(),
        previousId: step.id,
        agentId: agentId,
        responseId: step.responseId,
        outcome: HistoryOutcome.completed,
      ),
    );
  } else if (entries.isEmpty && agentId != primaryAgentSessionId) {
    positions.add(
      PositionChanged(
        id: nextEid(),
        previousId: null,
        agentId: agentId,
        assignmentId: agentId,
        outcome: HistoryOutcome.completed,
      ),
    );
  }
  String? parent;
  for (final row in entries) {
    final group = switch (row) {
      MessageEntry(:final responseId) ||
      JobReportEntry(:final responseId) ||
      AgentMessageEntry(:final responseId) => 'response-$responseId',
      _ => null,
    };
    final input = row is MessageEntry && row.entry.role == Role.user;
    positions.add(
      PositionChanged(
        id: nextEid(),
        previousId: positions.lastOrNull?.id,
        agentId: agentId,
        entries: [HistoryEntry(id: row.id, parentId: parent)],
        responseId: group,
        admission: input
            ? Admission(preRevisionId: 'initial', userEntryId: row.id)
            : null,
        outcome: HistoryOutcome.completed,
      ),
    );
    parent = row.id;
  }
  return SessionRestored(
    session: SessionIdentity(
      id: id,
      workingDirectory: directory,
      createdAt: created,
    ),
    revision: SessionRevision(
      id: 'initial',
      version: positions.length,
      primaryId: primaryAgentSessionId,
      operations: [...operations, ...positions],
    ),
    updatedAt: created,
    entries: {for (final row in entries) row.id: row},
    draft: null,
  );
}

// ── Event builders ────────────────────────────────────────
//
// The runtime streams a growing assistant entry with stable entry/block
// ids; deltas sharing an id coalesce into one block in the mirror.

final asstEntryId = TranscriptEntryId.v7();
final textBlockId = TranscriptBlockId.v7();
final reasoningBlockId = TranscriptBlockId.v7();

/// The runtime announcing a turn over [transcript] — what it was handed to
/// run, which it mirrors back verbatim.
AgentStarted started({
  AgentHandle agent = agentHandle,
  Transcript? transcript,
}) => AgentStarted(
  timestamp: DateTime.utc(2025),
  agent: agent,
  transcript: transcript ?? emptyTranscript(),
);

AgentTextDelta text(String value, {AgentHandle agent = agentHandle}) =>
    AgentTextDelta(
      timestamp: DateTime.utc(2025),
      agent: agent,
      entryId: asstEntryId,
      blockId: textBlockId,
      text: value,
    );

AgentReasoningDelta reasoning(String value) => AgentReasoningDelta(
  timestamp: DateTime.utc(2025),
  agent: agentHandle,
  entryId: asstEntryId,
  blockId: reasoningBlockId,
  text: value,
);

AgentToolResponseApplied resultApplied(ToolCallResponse response) =>
    AgentToolResponseApplied(
      timestamp: DateTime.utc(2025),
      agent: agentHandle,
      entryId: TranscriptEntryId.v7(),
      blockId: TranscriptBlockId.v7(),
      response: response,
    );
