import 'dart:async';

import 'package:config_repository/config_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_record_repository/tool_record_repository.dart';
import 'package:tools_use_case/src/records/tool_record_index.dart';
import 'package:tools_use_case/tools_use_case.dart';

class _Outputs extends Mock implements ToolOutputAccess {}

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
  identity: ToolCallIdentity(
    conversationId: conversationId,
    agentId: agentId,
    responseId: 'r',
    callId: id,
  ),
  outputPath: '/out/$conversationId/$agentId/tools/$id',
  maxOutputChars: 4000,
);

ToolCallResponse _response(String id, {Contribution? contribution = _stored}) =>
    ToolCallSucceeded(
      callId: id,
      toolName: 'web_fetch',
      content: 'page',
      elapsedMs: 1,
      contribution: contribution,
    );

void main() {
  final configKeys = ToolsConfigKeys.defaults();

  late _Outputs outputs;
  late Set<String> revoked;
  late _MockToolRecordRepository records;
  late _MockConfig config;

  /// What is on disk, by output path.
  late Map<String, String> onDisk;

  /// Reads held open until the test completes them, by output path.
  late Map<String, Completer<String?>> pending;

  /// How many times each path was read.
  late Map<String, int> reads;

  String pathOf(String conversationId, String agentId, String callId) =>
      _layout.toolOutput(
        ToolCallIdentity(
          conversationId: conversationId,
          agentId: agentId,
          responseId: 'r',
          callId: callId,
        ),
      );

  String pathFrom(Invocation invocation) =>
      invocation.positionalArguments.single as String;

  ToolOutput? selected(String agent, String id) {
    final identity = ToolCallIdentity(
      conversationId: 'conversation-1',
      agentId: agent,
      responseId: 'r',
      callId: id,
    );
    if (revoked.contains(id)) return null;
    final extent = onDisk[_layout.toolOutput(identity)]?.length;
    if (extent == null) return null;
    return ToolOutput(
      identity: identity,
      toolName: 'web_fetch',
      evidenceId: 'receipt-$id',
      readableBytes: extent,
    );
  }

  setUp(() {
    outputs = _Outputs();
    records = _MockToolRecordRepository();
    config = _MockConfig();
    revoked = {};
    onDisk = {};
    pending = {};
    reads = {};
    when(() => outputs.newest).thenReturn([]);
    when(
      () => outputs.lookup(any(), any(), kind: ToolOutputKind.text),
    ).thenAnswer((invocation) {
      final args = invocation.positionalArguments.cast<String>();
      return selected(args.first, args.last);
    });
    when(() => outputs.watch(any(), any())).thenAnswer((invocation) {
      final args = invocation.positionalArguments.cast<String>();
      return Stream.value(selected(args.first, args.last));
    });
    when(
      () => records.sizeOf(any()),
    ).thenAnswer((invocation) async => onDisk[pathFrom(invocation)]?.length);
    when(
      () => records.textOf(any(), readableBytes: any(named: 'readableBytes')),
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

  void recordedCalls(List<String> recorded) =>
      when(
        () => outputs.newest,
      ).thenAnswer(
        (_) => recorded.map((id) => selected(primaryAgentSessionId, id)!),
      );

  ToolRecordIndex indexWith() {
    final index = ToolRecordIndex(
      outputs: outputs,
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

  test(
    'a displaced warm record cannot be read through a surviving request',
    () async {
      final path = pathOf('conversation-1', 'sub-1', 'call-1');
      onDisk[path] = 'hello';
      final index = indexWith();
      expect(
        await index.watch('call-1', agentId: 'sub-1').last,
        const ToolRecordReady('hello'),
      );
      revoked.add('call-1');
      onDisk[path] = 'hello displaced';
      expect(
        await index.watch('call-1', agentId: 'sub-1').single,
        const ToolRecordNone(),
      );
      expect(reads[path], 1);
    },
  );

  test('an old read cannot warm or publish after losing authority', () async {
    final path = pathOf('conversation-1', 'sub-1', 'call-1');
    onDisk[path] = 'hello';
    pending[path] = Completer<String?>();
    final index = indexWith();
    final shown = index.watch('call-1', agentId: 'sub-1').toList();
    await settle();
    revoked.add('call-1');
    pending.remove(path)!.complete('hello');
    expect(await shown, [
      const ToolRecordReading(bytes: 5),
      const ToolRecordNone(),
    ]);
    revoked.clear();
    expect(
      await index.watch('call-1', agentId: 'sub-1').last,
      const ToolRecordReady('hello'),
    );
    expect(reads[path], 2);
  });

  test('measures the qualified record at settlement', () async {
    final identity = _request('call-1').identity;
    onDisk[_layout.toolOutput(identity)] = 'work';
    expect(await indexWith().extent(identity), 4);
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
      _response('call-1', contribution: null),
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
