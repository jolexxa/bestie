import 'dart:async';

import 'package:agent_repository/src/agent/agent_configuration.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:agentic_session/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:prompt_builder/prompt_builder.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

export 'package:agentic_session/testing.dart';

class MockAgentRuntime extends Mock implements AgentRuntime {
  MockAgentRuntime() {
    when(() => supportsImages).thenReturn(false);
  }
}

/// A [SubagentSystemPromptBuilder] that always returns [prompt].
final class FixedSubagentSystemPromptBuilder
    implements SubagentSystemPromptBuilder {
  const FixedSubagentSystemPromptBuilder(this.prompt);

  final String prompt;

  @override
  String build() => prompt;
}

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

class MockAgent extends Mock implements Agent {
  MockAgent() {
    when(
      () => submitToolResults(any(), stepId: any(named: 'stepId')),
    ).thenAnswer((_) async => const SubmitToolResultsAccepted());
  }
}

class MockCompactionPromptContentBuilder extends Mock
    implements CompactionPromptContentBuilder {}

class MockConversationStore extends Mock implements ConversationStore {
  MockConversationStore() {
    when(
      () => commit(any()),
    ).thenAnswer((_) async => const Committed());
  }
}

class MockSnapshotReader extends Mock implements SnapshotReader {}

class MockConversationImages extends Mock implements ConversationImages {
  MockConversationImages() {
    when(() => reader(any())).thenReturn(MockSnapshotReader());
  }
}

class MockConversationCatalog extends Mock implements ConversationCatalog {}

/// Where sessions and tool output land in session and repository tests.
final testLayout = ConversationLayout(
  conversationsDir: '/conversations',
  path: p.posix,
);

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
  registerFallbackValue(<ToolReply>[]);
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

Future<void> pump([int times = 4]) async {
  for (var i = 0; i < times; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// What the repository is started under in tests.
const double testCompactionRatio = 0.85;
const int testMaxToolCallCharacters = 4000;
const testAgentConfiguration = AgentConfiguration(
  compactionRatio: testCompactionRatio,
  maxToolCallCharacters: testMaxToolCallCharacters,
);

const bashDefinition = ToolDefinition(
  name: 'bash',
  description: 'Run a command',
  parameters: {},
  onProgress: r'Running ${command}',
  onSuccess: 'Ran',
  onError: 'Failed',
);

const checksDefinition = ToolDefinition(
  name: 'test',
  description: 'Run checks',
  parameters: {},
  onProgress: 'Checking',
  onSuccess: 'Checked',
  onError: 'Failed',
);

Future<ToolCallIdentity> backgroundCall(
  ToolRequester owner,
  StreamController<AgentRuntimeEvent> events, {
  required AgentHandle agent,
  required ToolCall call,
  TranscriptEntryId? emitted,
}) async {
  final offered = owner.toolRequests.first;
  final entryId = emitted ?? TranscriptEntryId.v7();
  if (emitted == null) {
    events.add(
      AgentToolCallEmitted(
        timestamp: DateTime.utc(2026),
        agent: agent,
        entryId: entryId,
        blockId: TranscriptBlockId.v7(),
        toolCall: call,
      ),
    );
  }
  events.add(
    AgentToolsRequested(
      timestamp: DateTime.utc(2026),
      agent: agent,
      entry: TranscriptEntry(
        id: entryId,
        role: Role.assistant,
        blocks: [
          TranscriptToolCallBlock(
            id: TranscriptBlockId.v7(),
            toolCall: call,
            stat: BlockStat(
              startedAt: DateTime.utc(2026),
              endedAt: DateTime.utc(2026),
            ),
          ),
        ],
      ),
      toolCalls: [call],
    ),
  );
  final request = await offered;
  final registration = owner.claim(request)!;
  addTearDown(registration.release);
  expect(owner.claim(request), isNull);
  request.settle(
    ToolCallInBackground(
      callId: call.id,
      toolName: call.name,
      content: 'private handle',
    ),
  );
  owner.noteRunningInBackground(
    JobRunningInBackground.stamped(
      identity: request.identity,
      toolName: call.name,
      arguments: call.arguments,
      definition: request.definition,
    ),
  );
  await pump();
  return request.identity;
}
