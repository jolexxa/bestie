import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

/// Coverage for small leaf files: pure getters and value classes that the
/// wider repository suite doesn't exercise.
void main() {
  group('TimelineItem', () {
    test('a tool call draft is a frontier row with only its moment', () {
      final draft = ToolCallDraftTimelineItem(
        id: 'd0',
        timestamp: DateTime.utc(2025),
      );
      expect(draft.timestamp, DateTime.utc(2025));
    });

    test('default childSelectionCount is 0', () {
      final item = MessageTimelineItem(
        id: 'u0',
        role: Role.user,
        timestamp: DateTime.utc(2025),
        blocks: const [],
      );
      expect(item.childSelectionCount, 0);
    });

    test('a compaction marker reads to the model as the framed summary', () {
      final marker = CompactionMarkerTimelineItem(
        id: 'c0',
        timestamp: DateTime.utc(2025),
        summary: 'We talked.',
        tokensBefore: 10,
      );
      expect(marker.modelText, composeCompactionMemoryText('We talked.'));
      expect(marker.modelText, contains('<summary>\nWe talked.\n</summary>'));
    });
  });

  test('projects idle and in-progress conversation state fields', () {
    const idle = ConversationIdle(
      timelineItems: [],
      conversationPhase: ConversationPhase.idle,
    );
    const active = TurnInProgress(
      timelineItems: [],
      conversationPhase: ConversationPhase.turnInFlight,
      activity: TurnActivity.executingTools,
      reasoningSnippet: 'thinking',
    );

    expect(idle.failure, isNull);
    expect(active.activity, TurnActivity.executingTools);
    expect(active.reasoningSnippet, 'thinking');
  });

  test('keeps subagent and turn failure summaries explicit', () {
    const subagent = SubagentSummary(
      id: 'agent',
      title: 'research',
      status: SubagentStatus.completed,
    );
    const failure = TurnFailure(
      reason: AgentRunFailureReason.loopFailed,
      message: 'offline',
    );

    expect(subagent.status, SubagentStatus.completed);
    expect(failure.summary, 'loopFailed: offline');
  });
}
