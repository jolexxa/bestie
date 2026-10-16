import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_tools_use_case/src/records/tool_record_index.dart';
import 'package:config_repository/config_repository.dart';
import 'package:conversation_layout/conversation_layout.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_record_repository/tool_record_repository.dart';

class _MockAgentSession extends Mock implements AgentSession {}

class _MockAgentTranscript extends Mock implements AgentTranscript {}

const _idle = ConversationIdle(
  timelineItems: [],
  conversationPhase: ConversationPhase.idle,
);

/// A transcript in which one call per id in [recorded] answered with a text
/// record, oldest first.
Transcript _transcriptOf({List<String> recorded = const []}) => Transcript(
  id: TranscriptId.v7(),
  revision: 1,
  entries: [
    for (final callId in recorded)
      TranscriptEntry(
        id: TranscriptEntryId.v7(),
        role: Role.tool,
        blocks: [
          TranscriptToolCallResponseBlock(
            id: TranscriptBlockId.v7(),
            response: ToolCallSucceeded(
              callId: callId,
              toolName: 'web_fetch',
              content: 'page',
              elapsedMs: 1,
              contributions: const [_stored],
            ),
          ),
        ],
      ),
  ],
);

class _MockToolRecordRepository extends Mock implements ToolRecordRepository {}

class _MockConfig extends Mock implements ConfigKeyResolver {}

final _layout = ConversationLayout(conversationsDir: '/out', path: p.posix);

const _stored = StoredOutputContribution(summary: 'a page', lines: 1, chars: 4);

ToolCallRequest _request(
  String id, {
  String conversationId = 'conversation-1',
  String agentId = primaryAgentSessionId,
}) => ToolCallRequest(
  ToolCallDefault(id: id, name: 'web_fetch', arguments: const {}),
  definition: const ToolDefinition(
    name: 'web_fetch',
    description: 'Fetches.',
    parameters: {},
    onProgress: 'Fetching',
    onSuccess: 'Fetched',
    onError: 'Fetch failed',
  ),
  conversationId: conversationId,
  agentId: agentId,
  outputPath: '/out/$conversationId/$agentId/tools/$id',
  maxOutputChars: 4000,
);

ToolCallResponse _response(
  String id, {
  List<Contribution> contributions = const [_stored],
}) => ToolCallSucceeded(
  callId: id,
  toolName: 'web_fetch',
  content: 'page',
  elapsedMs: 1,
  contributions: contributions,
);

void main() {
  final configKeys = ToolsConfigKeys.defaults();

  late _MockAgentSession primary;
  late _MockAgentTranscript transcript;
  late _MockToolRecordRepository records;
  late _MockConfig config;
  late StreamController<ConversationState> states;
  late String conversation;

  /// What is on disk, by output path.
  late Map<String, String> onDisk;

  /// Reads held open until the test completes them, by output path.
  late Map<String, Completer<String?>> pending;

  /// How many times each path was read.
  late Map<String, int> reads;

  String pathOf(String conversationId, String agentId, String callId) =>
      _layout.toolOutput(
        conversationId: conversationId,
        agentId: agentId,
        callId: callId,
      );

  String pathFrom(Invocation invocation) =>
      invocation.positionalArguments.single as String;

  setUp(() {
    primary = _MockAgentSession();
    transcript = _MockAgentTranscript();
    records = _MockToolRecordRepository();
    config = _MockConfig();
    states = StreamController<ConversationState>.broadcast();
    conversation = 'conversation-1';
    onDisk = {};
    pending = {};
    reads = {};
    when(() => primary.transcript).thenReturn(transcript);
    when(() => primary.stream).thenAnswer((_) => states.stream);
    when(() => transcript.conversationId).thenAnswer((_) => conversation);
    when(() => transcript.transcript).thenReturn(_transcriptOf());
    when(
      () => records.sizeOf(any()),
    ).thenAnswer((invocation) async => onDisk[pathFrom(invocation)]?.length);
    when(() => records.textOf(any())).thenAnswer((invocation) {
      final path = pathFrom(invocation);
      reads[path] = (reads[path] ?? 0) + 1;
      final held = pending[path];
      if (held != null) return held.future;
      return Future.value(onDisk[path]);
    });
    when(
      () => config.resolve(configKeys.inspectorHistory.global),
    ).thenReturn(2);
  });

  tearDown(() => states.close());

  /// Makes [recorded], newest first, the calls that left a record.
  void recordedCalls(List<String> recorded) => when(
    () => transcript.transcript,
  ).thenReturn(_transcriptOf(recorded: recorded.reversed.toList()));

  /// Moves the primary into conversation [id].
  void enter(String id) {
    conversation = id;
    states.add(_idle);
  }

  ToolRecordIndex indexWith() {
    final index = ToolRecordIndex(
      primary: primary,
      records: records,
      layout: _layout,
      config: config,
      configKeys: configKeys,
    );
    addTearDown(index.dispose);
    return index;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('says when a call left no record', () async {
    final index = indexWith();

    expect(
      await index.watch('call-1', agentId: primaryAgentSessionId).toList(),
      [const ToolRecordNone()],
    );
  });

  test('reads a cold record, saying how much is on its way first', () async {
    onDisk[pathOf('conversation-1', 'sub-1', 'call-1')] = 'hello';
    final index = indexWith();

    expect(await index.watch('call-1', agentId: 'sub-1').toList(), [
      const ToolRecordReading(bytes: 5),
      const ToolRecordReady('hello'),
    ]);
  });

  test('serves a record warm once it has been read', () async {
    final path = pathOf('conversation-1', 'sub-1', 'call-1');
    onDisk[path] = 'hello';
    final index = indexWith();
    await index.watch('call-1', agentId: 'sub-1').toList();

    expect(await index.watch('call-1', agentId: 'sub-1').toList(), [
      const ToolRecordReady('hello'),
    ]);
    expect(reads[path], 1);
  });

  test('watchers arriving together share one read', () async {
    final path = pathOf('conversation-1', 'sub-1', 'call-1');
    onDisk[path] = 'hello';
    pending[path] = Completer<String?>();
    final index = indexWith();

    final first = index.watch('call-1', agentId: 'sub-1').toList();
    final second = index.watch('call-1', agentId: 'sub-1').toList();
    await settle();
    pending[path]!.complete('hello');

    expect((await first).last, const ToolRecordReady('hello'));
    expect((await second).last, const ToolRecordReady('hello'));
    expect(reads[path], 1);
  });

  test('a record that vanishes mid-read ends as nothing', () async {
    final path = pathOf('conversation-1', 'sub-1', 'call-1');
    onDisk[path] = 'hello';
    pending[path] = Completer<String?>();
    final index = indexWith();

    final seen = index.watch('call-1', agentId: 'sub-1').toList();
    await settle();
    pending[path]!.complete(null);

    expect((await seen).last, const ToolRecordNone());
  });

  test('warms what a call left when it settles with a record', () async {
    final path = pathOf('conversation-1', primaryAgentSessionId, 'call-1');
    onDisk[path] = 'hello';
    final index = indexWith()..settled(_request('call-1'), _response('call-1'));
    await settle();

    expect(
      await index.watch('call-1', agentId: primaryAgentSessionId).first,
      const ToolRecordReady('hello'),
    );
    expect(reads[path], 1);
  });

  test('leaves a call alone when it settled without a record', () async {
    final path = pathOf('conversation-1', primaryAgentSessionId, 'call-1');
    onDisk[path] = 'hello';
    indexWith().settled(
      _request('call-1'),
      _response('call-1', contributions: const []),
    );
    await settle();

    expect(reads[path], isNull);
  });

  test("leaves another conversation's call alone when it settles", () async {
    final path = pathOf('conversation-2', primaryAgentSessionId, 'call-1');
    onDisk[path] = 'hello';
    indexWith().settled(
      _request('call-1', conversationId: 'conversation-2'),
      _response('call-1'),
    );
    await settle();

    expect(reads[path], isNull);
  });

  test('keeps only the newest records warm', () async {
    for (final callId in ['call-1', 'call-2', 'call-3']) {
      onDisk[pathOf('conversation-1', 'sub-1', callId)] = callId;
    }
    final index = indexWith();
    for (final callId in ['call-1', 'call-2', 'call-3']) {
      await index.watch(callId, agentId: 'sub-1').toList();
    }

    expect(
      await index.watch('call-1', agentId: 'sub-1').first,
      const ToolRecordReading(bytes: 6),
    );
    expect(
      await index.watch('call-3', agentId: 'sub-1').first,
      const ToolRecordReady('call-3'),
    );
  });

  test('warms the newest records of the conversation it opens in', () async {
    recordedCalls(const ['call-3', 'call-2', 'call-1']);
    for (final callId in ['call-1', 'call-2', 'call-3']) {
      onDisk[pathOf('conversation-1', primaryAgentSessionId, callId)] = callId;
    }
    final index = indexWith();
    await settle();

    expect(
      await index.watch('call-3', agentId: primaryAgentSessionId).first,
      const ToolRecordReady('call-3'),
    );
    expect(
      await index.watch('call-2', agentId: primaryAgentSessionId).first,
      const ToolRecordReady('call-2'),
    );
    expect(
      reads[pathOf('conversation-1', primaryAgentSessionId, 'call-1')],
      isNull,
    );
  });

  test(
    'entering a conversation lets the last one go and warms the new',
    () async {
      final old = pathOf('conversation-1', 'sub-1', 'call-1');
      onDisk[old] = 'old';
      final fresh = pathOf('conversation-2', primaryAgentSessionId, 'call-9');
      onDisk[fresh] = 'fresh';
      final index = indexWith();
      await index.watch('call-1', agentId: 'sub-1').toList();
      recordedCalls(const ['call-9']);

      enter('conversation-2');
      await settle();
      enter('conversation-2');
      await settle();

      expect(reads[fresh], 1);
      expect(
        await index.watch('call-9', agentId: primaryAgentSessionId).first,
        const ToolRecordReady('fresh'),
      );
      expect(
        await index.watch('call-1', agentId: 'sub-1').first,
        const ToolRecordNone(),
      );
    },
  );

  test('stops prewarming once the conversation moves on', () async {
    recordedCalls(const ['call-2', 'call-1']);
    final first = pathOf('conversation-1', primaryAgentSessionId, 'call-1');
    final second = pathOf('conversation-1', primaryAgentSessionId, 'call-2');
    onDisk[first] = 'one';
    onDisk[second] = 'two';
    pending[first] = Completer<String?>();
    indexWith();
    await settle();
    recordedCalls(const []);

    enter('conversation-2');
    await settle();
    pending[first]!.complete('one');
    await settle();

    expect(reads[second], isNull);
  });

  test('lets go of a read that lands after it is disposed', () async {
    final path = pathOf('conversation-1', 'sub-1', 'call-1');
    onDisk[path] = 'hello';
    pending[path] = Completer<String?>();
    final index = indexWith();
    final seen = index.watch('call-1', agentId: 'sub-1').toList();
    await settle();

    await index.dispose();
    pending[path]!.complete('hello');

    expect((await seen).last, const ToolRecordReady('hello'));
    pending.remove(path);
    expect(
      await index.watch('call-1', agentId: 'sub-1').first,
      const ToolRecordReading(bytes: 5),
    );
  });

  test('ignores a settlement after it is disposed', () async {
    final path = pathOf('conversation-1', primaryAgentSessionId, 'call-1');
    onDisk[path] = 'hello';
    final index = indexWith();
    await index.dispose();

    index.settled(_request('call-1'), _response('call-1'));
    await settle();

    expect(reads[path], isNull);
  });
}
