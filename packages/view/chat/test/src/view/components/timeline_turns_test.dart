import 'package:bestie_chat_view/src/view/components/timeline_turns.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

final _when = DateTime.utc(2026);

MessageTimelineItem _message(Role role, {bool running = false}) =>
    MessageTimelineItem(
      id: 'm-${role.name}-$running',
      role: role,
      timestamp: _when,
      responseId: 0,
      blocks: const [],
      running: running,
    );

MessageTimelineItem _thoughtful() => MessageTimelineItem(
  id: 'm-thoughtful',
  role: Role.assistant,
  timestamp: _when,
  blocks: [
    TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'x'),
    TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: 'so'),
  ],
);

ReasoningStubTimelineItem _reasoning({bool running = false}) =>
    ReasoningStubTimelineItem(
      id: 'r-$running',
      timestamp: _when,
      text: 'x',
      running: running,
    );

ToolActivityTimelineItem _tool({bool running = false}) =>
    ToolActivityTimelineItem(
      id: 't-$running',
      timestamp: _when,
      stat: BlockStat(startedAt: _when, endedAt: _when),
      toolCall: const ToolCallDefault(id: 'tc', name: 'shell', arguments: {}),
      running: running,
    );

final _compaction = CompactionMarkerTimelineItem(
  id: 'c',
  timestamp: _when,
  summary: 'rolling memory',
  tokensBefore: 48000,
);

final _notice = NoticeTimelineItem(id: 'n', timestamp: _when, text: 'hi');

final _draft = ToolCallDraftTimelineItem(id: 'd', timestamp: _when);

void main() {
  final user = _message(Role.user);
  final bestie = _message(Role.assistant);

  group('Speaker', () {
    test('measures the label column from the widest label', () {
      expect(Speaker.labelWidth, 6);
    });
  });

  group('speaker', () {
    test('reads messages by role and the rest by kind', () {
      expect(user.speaker, Speaker.user);
      expect(bestie.speaker, Speaker.bestie);
      expect(_message(Role.system).speaker, Speaker.system);
      expect(_reasoning().speaker, Speaker.bestie);
      expect(_tool().speaker, Speaker.bestie);
      expect(_draft.speaker, Speaker.bestie);
      expect(_notice.speaker, Speaker.system);
      expect(_compaction.speaker, isNull);
    });
  });

  group('turnStartAt', () {
    test('labels the first row of a run and none of the rest', () {
      final items = [user, _reasoning(), _tool(), bestie];
      expect(TimelineTurns(items).turnStartAt(0), Speaker.user);
      expect(TimelineTurns(items).turnStartAt(1), Speaker.bestie);
      expect(TimelineTurns(items).turnStartAt(2), isNull);
      expect(TimelineTurns(items).turnStartAt(3), isNull);
    });

    test('a marker breaks the run and takes no label itself', () {
      final items = [bestie, _compaction, bestie];
      expect(TimelineTurns(items).turnStartAt(1), isNull);
      expect(TimelineTurns(items).turnStartAt(2), Speaker.bestie);
    });
  });

  group('spinsAt', () {
    test('spins the label row while the turn runs', () {
      final items = [user, _reasoning(), _tool(), _tool(running: true)];
      expect(TimelineTurns(items).spinsAt(0), isFalse);
      expect(TimelineTurns(items).spinsAt(1), isTrue);
    });

    test('spins no row but the label row, live or not', () {
      final items = [
        user,
        _reasoning(),
        _tool(),
        _tool(running: true),
        _message(Role.assistant, running: true),
      ];
      expect(TimelineTurns(items).spinsAt(2), isFalse);
      expect(TimelineTurns(items).spinsAt(3), isFalse);
      expect(TimelineTurns(items).spinsAt(4), isFalse);
    });
  });

  group('turn bounds', () {
    test('spans the run of one speaker', () {
      final items = [user, _reasoning(), _tool(), bestie, _compaction, bestie];
      expect(TimelineTurns(items).turnFirstAt(3), 1);
      expect(TimelineTurns(items).turnLastAt(1), 3);
      expect(TimelineTurns(items).turnFirstAt(0), 0);
      expect(TimelineTurns(items).turnLastAt(0), 0);
      expect(TimelineTurns(items).turnLastAt(5), 5);
    });

    test('a marker is a turn of its own and shares none', () {
      final items = [bestie, _compaction, bestie];
      expect(TimelineTurns(items).turnFirstAt(1), 1);
      expect(TimelineTurns(items).turnLastAt(1), 1);
      expect(TimelineTurns(items).sharesTurn(1, 1), isFalse);
    });

    test('rows share a turn only with their own run', () {
      final items = [user, _reasoning(), _tool(), bestie];
      expect(TimelineTurns(items).sharesTurn(1, 3), isTrue);
      expect(TimelineTurns(items).sharesTurn(3, 1), isTrue);
      expect(TimelineTurns(items).sharesTurn(0, 1), isFalse);
    });
  });

  group('turnRunningAt', () {
    test('is true anywhere in a turn with a running row', () {
      final items = [user, _reasoning(), _tool(running: true)];
      expect(TimelineTurns(items).turnRunningAt(0), isFalse);
      expect(TimelineTurns(items).turnRunningAt(1), isTrue);
      expect(TimelineTurns(items).turnRunningAt(2), isTrue);
    });

    test('a draft and a streaming message count as running', () {
      expect(TimelineTurns([_draft]).turnRunningAt(0), isTrue);
      expect(
        TimelineTurns([
          _message(Role.assistant, running: true),
        ]).turnRunningAt(0),
        isTrue,
      );
    });

    test('a settled row never runs', () {
      expect(TimelineTurns([_notice]).turnRunningAt(0), isFalse);
      expect(TimelineTurns([_tool(), _tool()]).turnRunningAt(0), isFalse);
    });

    test('stops at the turn boundary and ignores markers', () {
      final items = [_tool(running: true), _compaction, bestie];
      expect(TimelineTurns(items).turnRunningAt(1), isFalse);
      expect(TimelineTurns(items).turnRunningAt(2), isFalse);
    });
  });

  group('oneLine', () {
    test('stubs, drafts and markers are rows; messages are blocks', () {
      expect(_reasoning().oneLine, isTrue);
      expect(_tool().oneLine, isTrue);
      expect(_draft.oneLine, isTrue);
      expect(_compaction.oneLine, isTrue);
      expect(bestie.oneLine, isFalse);
      expect(_thoughtful().oneLine, isFalse);
      expect(_notice.oneLine, isFalse);
    });
  });

  group('gapAbove', () {
    test('the first row has none', () {
      expect(TimelineTurns([user]).gapAbove(0), isFalse);
    });

    test('stubs of one turn stack', () {
      expect(TimelineTurns([_reasoning(), _tool()]).gapAbove(1), isFalse);
    });

    test('the answer after a stack gets one', () {
      expect(TimelineTurns([_tool(), bestie]).gapAbove(1), isTrue);
    });

    test('turns are set apart', () {
      expect(TimelineTurns([user, bestie]).gapAbove(1), isTrue);
    });

    test('markers get one on both sides', () {
      final items = [_tool(), _compaction, _tool()];
      expect(TimelineTurns(items).gapAbove(1), isTrue);
      expect(TimelineTurns(items).gapAbove(2), isTrue);
    });
  });
}
