import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockAgentTranscript extends Mock implements AgentTranscript {}

TranscriptEntry _call(String callId, {required String name}) => TranscriptEntry(
  id: TranscriptEntryId.v7(),
  role: Role.assistant,
  blocks: [
    TranscriptToolCallBlock(
      id: TranscriptBlockId.v7(),
      stat: BlockStat(
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
      ),
      toolCall: ToolCallDefault(id: callId, name: name, arguments: const {}),
    ),
  ],
);

TranscriptEntry _answer(String callId, {bool recorded = false}) =>
    TranscriptEntry(
      id: TranscriptEntryId.v7(),
      role: Role.tool,
      blocks: [
        TranscriptToolCallResponseBlock(
          id: TranscriptBlockId.v7(),
          response: ToolCallSucceeded(
            callId: callId,
            toolName: 'bash',
            content: 'ok',
            contributions: [
              if (recorded)
                const StoredOutputContribution(
                  summary: 'kept',
                  lines: 1,
                  chars: 2,
                ),
            ],
          ),
        ),
      ],
    );

void main() {
  late _MockAgentTranscript history;

  setUp(() => history = _MockAgentTranscript());

  void holds(List<TranscriptEntry> entries) =>
      when(
        () => history.transcript,
      ).thenReturn(
        Transcript(id: TranscriptId.v7(), revision: 1, entries: entries),
      );

  test('lists the calls to a tool newest first', () {
    holds([
      _call('call-1', name: 'bash'),
      _call('call-2', name: 'web'),
      _call('call-3', name: 'bash'),
    ]);

    expect(history.toolCallIds(toolName: 'bash'), ['call-3', 'call-1']);
    expect(history.toolCallIds(toolName: 'web'), ['call-2']);
    expect(history.toolCallIds(toolName: 'none'), isEmpty);
  });

  test('lists the calls that left a record newest first', () {
    holds([
      _answer('call-1', recorded: true),
      _answer('call-2'),
      _answer('call-3', recorded: true),
    ]);

    expect(history.recordedCallIds(), ['call-3', 'call-1']);
  });

  test('has no recorded calls when nothing was answered', () {
    holds([]);

    expect(history.recordedCallIds(), isEmpty);
  });
}
