import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Coverage for small leaf files: pure getters and value classes that the
/// wider repository suite doesn't exercise.
void main() {
  test('progress identifies the call and its measured work', () {
    const progress = TurnToolProgress(
      'call1',
      JobProgress('reading', completed: 2, total: 5),
    );
    expect(progress.callId, 'call1');
    expect(progress.update.fraction, 0.4);
  });
  test('turns distinguish intermediate output from terminal outcomes', () {
    const events = <TurnEvent>[
      TurnText('checking'),
      TurnCall(ToolCallDefault(id: 'one', name: 'read', arguments: {})),
      TurnReply(
        ToolCallSucceeded(callId: 'one', toolName: 'read', content: 'ok'),
      ),
      TurnFinished(),
      TurnStopped(),
      TurnErrored(TurnFailure(reason: AgentRunFailureReason.loopFailed)),
    ];
    expect(events.whereType<TurnEnded>(), events.skip(3));
    expect(events.whereType<TurnText>().single.text, 'checking');
    expect(
      events.whereType<TurnReply>().single.response.callId,
      events.whereType<TurnCall>().single.call.id,
    );
    expect(
      events.whereType<TurnErrored>().single.failure.reason,
      AgentRunFailureReason.loopFailed,
    );
  });
  group('TimelineItem', () {
    test('a tool call draft is a frontier row with only its moment', () {
      final draft = ToolCallDraftTimelineItem(
        id: 'd0',
        timestamp: DateTime.utc(2025),
      );
      expect(draft.timestamp, DateTime.utc(2025));
    });

    test('a message without reasoning has no thought', () {
      final item = MessageTimelineItem(
        id: 'u0',
        role: Role.user,
        timestamp: DateTime.utc(2025),
        blocks: [
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'hi'),
        ],
      );
      expect(item.reasoning, isNull);
    });

    test('a thought spans every reasoning block of the message', () {
      final start = DateTime.utc(2025);
      final item = MessageTimelineItem(
        id: 'a0',
        role: Role.assistant,
        timestamp: start,
        blocks: [
          TranscriptReasoningBlock(
            id: TranscriptBlockId.v7(),
            text: 'hmm ',
            stat: BlockStat(
              startedAt: start,
              endedAt: start.add(const Duration(milliseconds: 500)),
              tokenCount: 3,
            ),
          ),
          TranscriptReasoningBlock(
            id: TranscriptBlockId.v7(),
            text: 'yes',
            stat: BlockStat(
              startedAt: start.add(const Duration(milliseconds: 500)),
              endedAt: start.add(const Duration(milliseconds: 1200)),
              tokenCount: 4,
            ),
          ),
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'so'),
        ],
      );
      final thought = item.reasoning!;
      expect(thought.text, 'hmm yes');
      expect(thought.stat?.elapsedMs, 1200);
      expect(thought.stat?.tokenCount, 7);
      expect(item.text, 'so');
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
      timeline: ConversationTimeline.empty,
      conversationPhase: ConversationPhase.idle,
    );
    const active = TurnInProgress(
      timeline: ConversationTimeline.empty,
      conversationPhase: ConversationPhase.turnInFlight,
      activity: TurnActivity.executingTools,
      reasoningSnippet: 'thinking',
    );

    expect(idle.failure, isNull);
    expect(idle.timelineItems, isEmpty);
    expect(active.activity, TurnActivity.executingTools);
    expect(active.reasoningSnippet, 'thinking');
  });

  test('a past call keeps its number without renaming the agent', () {
    const past = VoiceSummary(
      id: 'earlier',
      status: VoiceStatus.ended,
      callNumber: 2,
    );
    expect(past.name, voiceAgentName);
    expect(past.callNumber, 2);
    expect(past.status, VoiceStatus.ended);
  });

  test('keeps subagent and turn failure summaries explicit', () {
    const subagent = WorkerSummary(
      id: 'agent',
      name: AgentName('RSRCH'),
      status: WorkerStatus.completed,
    );
    const failure = TurnFailure(
      reason: AgentRunFailureReason.loopFailed,
      message: 'offline',
    );

    expect(subagent.status, WorkerStatus.completed);
    expect(failure.summary, 'loopFailed: offline');
  });
}
