import 'dart:async';

import 'package:agent_repository/agent_repository.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_tools_use_case/src/records/tool_record_index.dart';
import 'package:config_repository/config_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _MockAgentRepository extends Mock implements AgentRepository {}

class _MockConfig extends Mock implements ConfigKeyResolver {}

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
  outputPath: '/out/$conversationId/$agentId/$id',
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

  late _MockAgentRepository agents;
  late _MockConfig config;
  late StreamController<String> conversations;

  /// What is on disk, by output path.
  late Map<String, String> onDisk;

  /// Reads held open until the test completes them, by output path.
  late Map<String, Completer<String?>> pending;

  /// How many times each path was read.
  late Map<String, int> reads;

  String pathOf(String conversationId, String agentId, String callId) =>
      '/out/$conversationId/$agentId/$callId';

  String pathFrom(Invocation invocation) => pathOf(
    invocation.namedArguments[#conversationId] as String,
    invocation.namedArguments[#agentId] as String,
    invocation.namedArguments[#callId] as String,
  );

  setUp(() {
    agents = _MockAgentRepository();
    config = _MockConfig();
    conversations = StreamController<String>.broadcast();
    onDisk = {};
    pending = {};
    reads = {};
    when(() => agents.primaryConversationId).thenReturn('conversation-1');
    when(
      () => agents.primaryConversationIds,
    ).thenAnswer((_) => conversations.stream);
    when(agents.primaryRecordedCallIds).thenReturn(const []);
    when(
      () => agents.toolOutputPath(
        conversationId: any(named: 'conversationId'),
        agentId: any(named: 'agentId'),
        callId: any(named: 'callId'),
      ),
    ).thenAnswer(pathFrom);
    when(
      () => agents.toolOutputSize(
        conversationId: any(named: 'conversationId'),
        agentId: any(named: 'agentId'),
        callId: any(named: 'callId'),
      ),
    ).thenAnswer((invocation) async => onDisk[pathFrom(invocation)]?.length);
    when(
      () => agents.toolOutputText(
        conversationId: any(named: 'conversationId'),
        agentId: any(named: 'agentId'),
        callId: any(named: 'callId'),
      ),
    ).thenAnswer((invocation) {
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

  tearDown(() => conversations.close());

  ToolRecordIndex indexWith() {
    final index = ToolRecordIndex(
      agents: agents,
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
    when(
      agents.primaryRecordedCallIds,
    ).thenReturn(const ['call-3', 'call-2', 'call-1']);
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
      when(agents.primaryRecordedCallIds).thenReturn(const ['call-9']);

      conversations.add('conversation-2');
      await settle();
      conversations.add('conversation-2');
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
    when(
      agents.primaryRecordedCallIds,
    ).thenReturn(const ['call-2', 'call-1']);
    final first = pathOf('conversation-1', primaryAgentSessionId, 'call-1');
    final second = pathOf('conversation-1', primaryAgentSessionId, 'call-2');
    onDisk[first] = 'one';
    onDisk[second] = 'two';
    pending[first] = Completer<String?>();
    indexWith();
    await settle();
    when(agents.primaryRecordedCallIds).thenReturn(const []);

    conversations.add('conversation-2');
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
