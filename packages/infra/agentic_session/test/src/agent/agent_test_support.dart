import 'dart:async';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:agentic_session/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prompt_builder/prompt_builder.dart';
import 'package:tool_protocol/tool_protocol.dart';

export 'package:agentic_session/testing.dart';

/// A [CompactionPromptContentBuilder] that always returns [content].
final class FixedCompactionPromptContentBuilder
    implements CompactionPromptContentBuilder {
  const FixedCompactionPromptContentBuilder(this.content);

  final CompactionPromptContent content;

  @override
  CompactionPromptContent build({
    required List<JobRunningInBackground> runningJobs,
    required List<RunningSubagent> runningSubagents,
  }) => content;
}

class MockAgent extends Mock implements Agent {}

class MockCompactionPromptContentBuilder extends Mock
    implements CompactionPromptContentBuilder {}

class MockPendingToolCalls extends Mock implements PendingToolCalls {}

class MockConversationStore extends Mock implements ConversationStore {
  MockConversationStore() {
    when(
      () => commit(any()),
    ).thenAnswer((_) async => const Committed());
  }
}

class MockSnapshotReader extends Mock implements SnapshotReader {}

void registerFallbacks() {
  registerFallbackValue(emptyTranscript());
  registerFallbackValue(agentHandle);
  registerFallbackValue(TranscriptEntryId.v7());
  registerFallbackValue(
    const AgentConfig(
      systemPrompt: '',
      sampling: SamplingOptions(seed: 0),
      reasoningMode: 'auto',
      compactionReasoningMode: 'auto',
      compactionRatio: 0.85,
      tools: [],
    ),
  );
  registerFallbackValue(TurnGoal.respond);
  registerFallbackValue(const TurnOptions.baseline(''));
  registerFallbackValue(<ToolCall>[]);
  registerFallbackValue(
    const ToolCallDefault(id: 'x', name: 'x', arguments: {}),
  );
  registerFallbackValue(<ToolCallResponse>[]);
  registerFallbackValue(
    const ToolCallSucceeded(callId: 'x', toolName: 'x', content: ''),
  );
  final root = restoredSession();
  registerFallbackValue(
    SessionChange(
      session: root.session,
      revision: root.revision,
      updatedAt: root.updatedAt,
    ),
  );
  registerFallbackValue(testCompactionPromptContent);
  registerFallbackValue(const <JobRunningInBackground>[]);
}

TranscriptEntry summaryTE(String text, {int tokensBefore = 0}) =>
    TranscriptEntry(
      id: TranscriptEntryId.v7(),
      role: Role.system,
      blocks: [
        TranscriptSummaryBlock(
          id: TranscriptBlockId.v7(),
          text: text,
          tokensBefore: tokensBefore,
        ),
      ],
    );

// ── Persisted entry builders ──────────────────────────────

AgenticSession openTestSession(
  MockConversationStore store, {
  SessionRestored? initial,
}) => AgenticSession(store: store, initial: initial ?? restoredSession());

Iterable<ConversationEntry> committedEntries(MockConversationStore store) =>
    verify(
      () => store.commit(captureAny()),
    ).captured.cast<SessionChange>().expand((change) => change.entries.values);

// ── View helpers ──────────────────────────────────────────

List<MessageTimelineItem> rowsOf(List<TimelineItem> items) => [
  for (final item in items)
    if (item is MessageTimelineItem) item,
];

/// The committed assistant transcript entry in [session]'s transcript.
TranscriptEntry committedAssistant(AgentSession session) => session
    .transcript
    .entries
    .whereType<MessageEntry>()
    .map((message) => message.entry)
    .firstWhere((entry) => entry.role == Role.assistant);

AgentPrefillProgress prefill({required int completed, required int total}) =>
    AgentPrefillProgress(
      timestamp: DateTime.utc(2025),
      agent: agentHandle,
      completed: completed,
      total: total,
    );

AgentCompactionStarted compactionStarted({
  int tokensBefore = 1000,
  int compactAt = 800,
  int contextSize = 2048,
}) => AgentCompactionStarted(
  timestamp: DateTime.utc(2025),
  agent: agentHandle,
  tokensBefore: tokensBefore,
  compactAt: compactAt,
  contextSize: contextSize,
);

AgentCompactionSucceeded compaction(String summary) {
  return AgentCompactionSucceeded(summary: summary, tokensAfter: 1);
}

ModelSnapshot modelSnapshot({
  String modelId = 'model-a',
  int contextSize = 4096,
  ModelCardPhase phase = ModelCardPhase.loading,
}) => ModelSnapshot(
  modelId: modelId,
  displayName: 'Model A',
  contextSize: contextSize,
  provider: 'OpenRouter',
  phase: phase,
);

Future<void> pump([int times = 4]) async {
  for (var i = 0; i < times; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// What the repository is started under in tests.
const double testCompactionRatio = 0.85;
const int testMaxToolCallCharacters = 4000;
