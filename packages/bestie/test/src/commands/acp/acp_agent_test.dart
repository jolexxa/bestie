import 'dart:async';
import 'dart:convert';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/commands/acp/acp_agent.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mcp_client/mcp_client.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _Sessions extends Mock implements AcpSessions {}

class _Agents extends Mock implements AgentsUseCase {}

class _Sandbox extends Mock implements SandboxUseCase {}

class _Client extends Mock implements acp.AppContext {}

void main() {
  late _Sessions sessions;
  late _Agents agents;
  late _Sandbox sandbox;
  late BehaviorSubject<ApprovalRequest?> asks;
  late StreamController<TurnEvent> events;
  late StreamController<List<int>> input;
  late StreamIterator<Map<String, dynamic>> output;
  late acp.AppContext connection;
  late AcpAgent agent;
  final cwd = Uri.base.toFilePath();

  void send(int? id, String method, Map<String, Object?> params) {
    input.add(
      utf8.encode(
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': ?id,
          'method': method,
          'params': params,
        })}\n',
      ),
    );
  }

  Future<Map<String, dynamic>> read() async {
    expect(await output.moveNext(), isTrue);
    return output.current;
  }

  Future<void> start() async {
    send(1, 'initialize', {
      'protocolVersion': 1,
      'clientCapabilities': <String, Object?>{},
    });
    final init = await read();
    expect(init['result'], containsPair('protocolVersion', 1));
    expect(
      init['result'],
      containsPair('agentCapabilities', containsPair('loadSession', true)),
    );
    expect(
      init['result'],
      containsPair(
        'agentCapabilities',
        containsPair(
          'mcpCapabilities',
          allOf(containsPair('http', true), containsPair('sse', true)),
        ),
      ),
    );
    send(2, 'session/new', {'cwd': cwd, 'mcpServers': <Object>[]});
    expect((await read())['result'], containsPair('sessionId', 'chat'));
  }

  void prompt(int id) => send(id, 'session/prompt', {
    'sessionId': 'chat',
    'prompt': [
      {'type': 'text', 'text': 'hello'},
    ],
  });

  setUpAll(() => registerFallbackValue(AcpSessionPlan(cwd)));

  setUp(() {
    input = StreamController<List<int>>();
    final bytes = StreamController<List<int>>();
    output = StreamIterator(
      bytes.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map((s) => jsonDecode(s) as Map<String, dynamic>),
    );
    sessions = _Sessions();
    agents = _Agents();
    sandbox = _Sandbox();
    asks = BehaviorSubject.seeded(null);
    when(() => sandbox.pendingApproval).thenAnswer((_) => asks.stream);
    events = StreamController<TurnEvent>.broadcast();
    when(
      () => agents.promptSaveFailures,
    ).thenAnswer((_) => const Stream.empty());
    when(() => agents.conversationId).thenReturn('chat');
    when(() => agents.sequencedEvents).thenAnswer(
      (_) => events.stream.map((event) => SessionTurnEvent(1, event)),
    );
    when(
      () => agents.prompt('hello'),
    ).thenAnswer((_) => PromptReserved(1, Future.value(true)));
    when(
      () => agents.cancelPrompt(1),
    ).thenAnswer((_) => events.add(const TurnStopped()));
    when(
      () => sessions.close(next: any(named: 'next')),
    ).thenAnswer((_) async {});
    when(
      () => sessions.prepare(any(), any()),
    ).thenAnswer((_) async => AcpSessionPlan(cwd));
    when(
      () => sessions.open(any(), any()),
    ).thenAnswer((_) async => AcpConversation(agents, sandbox));
    agent = AcpAgent(sessions);
    connection = agent.connect(acp.ndJsonStream(input.stream, bytes.sink));
  });

  tearDown(() async {
    await input.close();
    await connection.closed;
    await agent.dispose();
    await output.cancel();
    await events.close();
    await asks.close();
  });

  test(
    'unsupported options and stale session IDs leave the session active',
    () async {
      await start();
      send(3, 'session/new', {
        'cwd': cwd,
        'mcpServers': <Object>[],
        'additionalDirectories': [cwd],
      });
      expect(await read(), contains('error'));
      send(4, 'session/prompt', {
        'sessionId': 'old',
        'prompt': [
          {'type': 'text', 'text': 'hi'},
        ],
      });
      expect(await read(), contains('error'));
      send(5, 'session/prompt', {
        'sessionId': 'chat',
        'prompt': [
          {'type': 'image', 'data': 'AQ==', 'mimeType': 'image/png'},
        ],
      });
      expect(await read(), contains('error'));
      verifyNever(() => agents.prompt(any()));
      when(
        () => agents.prompt('note <file:///note>'),
      ).thenReturn(const PromptRejected());
      send(6, 'session/prompt', {
        'sessionId': 'chat',
        'prompt': [
          {'type': 'resource_link', 'name': 'note', 'uri': 'file:///note'},
        ],
      });
      expect(await read(), contains('error'));
      verify(() => agents.prompt('note <file:///note>')).called(1);
    },
  );

  test('a failed prompt write cannot end a later prompt on retry', () async {
    final incoming = StreamController<SessionTurnEvent>.broadcast();
    addTearDown(incoming.close);
    when(() => agents.sequencedEvents).thenAnswer((_) => incoming.stream);
    final admission = Completer<bool>();
    when(
      () => agents.prompt('hello'),
    ).thenReturn(PromptReserved(7, admission.future));
    await start();
    prompt(3);
    await pumpEventQueue();
    incoming
      ..add(const SessionTurnEvent(6, TurnText('background')))
      ..add(const SessionTurnEvent(6, TurnFinished()));
    expect(jsonEncode(await read()), contains('background'));
    admission.complete(false);
    final failed = await read();
    expect(failed['id'], 3);
    expect(failed['error'], containsPair('message', contains('save')));
    when(
      () => agents.prompt('hello'),
    ).thenAnswer((_) => PromptReserved(8, Future.value(true)));
    prompt(4);
    await pumpEventQueue();
    incoming
      ..add(const SessionTurnEvent(7, TurnFinished()))
      ..add(const SessionTurnEvent(9, TurnFinished()))
      ..add(const SessionTurnEvent(8, TurnStopped()));
    final response = await read();
    expect(response['id'], 4);
    expect(response['result'], containsPair('stopReason', 'cancelled'));
    send(null, 'session/cancel', {'sessionId': 'chat'});
    await pumpEventQueue();
    verifyNever(() => agents.cancelPrompt(any()));
  });

  for (final accepted in [false, true]) {
    test(
      'save failure ends the pending prompt once (admitted $accepted)',
      () async {
        final failure = StreamController<void>.broadcast();
        addTearDown(failure.close);
        final admission = Completer<bool>();
        if (accepted) admission.complete(true);
        when(() => agents.promptSaveFailures).thenAnswer((_) => failure.stream);
        when(
          () => agents.prompt('hello'),
        ).thenReturn(PromptReserved(1, admission.future));
        await start();
        prompt(3);
        await pumpEventQueue();
        failure
          ..add(null)
          ..add(null);
        final problem = await read();
        expect(problem['id'], 3);
        expect(problem['error'], containsPair('message', contains('Reload')));
        expect(failure.hasListener, isFalse);
        if (!accepted) admission.complete(true);
        events.add(const TurnFinished());
        when(() => agents.history).thenReturn([]);
        send(4, 'session/load', {
          'sessionId': 'chat',
          'cwd': cwd,
          'mcpServers': <Object>[],
        });
        expect((await read())['id'], 4);
        verify(() => agents.prompt('hello')).called(1);
        verify(() => agents.cancelPrompt(1)).called(1);
      },
    );
  }

  test('a failed shared disconnect can be retried', () async {
    await start();
    var attempts = 0;
    when(() => sessions.close(next: any(named: 'next'))).thenAnswer((_) async {
      if (++attempts == 1) throw acp.RequestError(-32000, 'busy');
    });
    final close = agent.dispose();
    expect(agent.dispose(), same(close));
    await expectLater(close, throwsA(isA<acp.RequestError>()));
    await agent.dispose();
    expect(attempts, 2);
  });

  test('cancellation targets only the pending admission', () async {
    final admission = Completer<bool>();
    when(
      () => agents.prompt('hello'),
    ).thenReturn(PromptReserved(47, admission.future));
    await start();
    prompt(3);
    await pumpEventQueue();
    send(null, 'session/cancel', {'sessionId': 'chat'});
    send(null, 'session/cancel', {'sessionId': 'chat'});
    await pumpEventQueue();
    verify(() => agents.cancelPrompt(47)).called(1);
    admission.complete(false);
    expect((await read())['result'], containsPair('stopReason', 'cancelled'));
  });

  test('reports a failed inference and accepts a subsequent turn', () async {
    await start();
    prompt(3);
    await pumpEventQueue();
    events.add(
      const TurnErrored(
        TurnFailure(
          reason: AgentRunFailureReason.loopFailed,
          message: 'inference failed',
        ),
      ),
    );
    expect(
      (await read())['error'],
      containsPair('message', contains('inference failed')),
    );
    prompt(4);
    await pumpEventQueue();
    events.add(const TurnFinished());
    expect((await read())['result'], containsPair('stopReason', 'end_turn'));
  });

  test('a closed turn stream fails the request', () async {
    await start();
    prompt(3);
    await pumpEventQueue();
    when(() => agents.cancelPrompt(1)).thenReturn(null);
    await events.close();
    expect(await read(), contains('error'));
  });

  test('streams before completion and supports the next turn', () async {
    await start();
    for (final id in [3, 4]) {
      prompt(id);
      await pumpEventQueue();
      events
        ..add(const TurnText('ok'))
        ..add(const TurnFinished());
      expect((await read())['method'], 'session/update');
      final reply = await read();
      expect(reply['id'], id);
      expect(reply['result'], containsPair('stopReason', 'end_turn'));
    }
  });

  test('tool progress updates the in-flight call', () async {
    await start();
    prompt(3);
    await pumpEventQueue();
    events
      ..add(
        const TurnToolProgress(
          'call',
          JobProgress('Reading', completed: 2, total: 4),
        ),
      )
      ..add(const TurnToolProgress('call', JobProgress('Processing')))
      ..add(const TurnFinished());
    for (final label in ['Reading 50%', 'Processing']) {
      final message = await read();
      final params = message['params'] as Map;
      expect(params['update'], containsPair('title', label));
      expect(params['update'], containsPair('toolCallId', 'call'));
    }
    expect((await read())['id'], 3);
  });

  test('rejects overlap and reads cancellation during generation', () async {
    await start();
    prompt(3);
    prompt(4);
    final rejected = await read();
    expect(rejected['id'], 4);
    expect(rejected, contains('error'));
    send(null, 'session/cancel', {'sessionId': 'chat'});
    expect((await read())['result'], containsPair('stopReason', 'cancelled'));
    prompt(5);
    await pumpEventQueue();
    events.add(const TurnFinished());
    expect((await read())['id'], 5);
  });

  test(
    'load replays only public history in order without a new turn',
    () async {
      await start();
      clearInteractions(sessions);
      when(() => agents.conversationId).thenReturn('123');
      TranscriptEntry entry(Role role, List<TranscriptBlock> blocks) =>
          TranscriptEntry(
            id: TranscriptEntryId.v7(),
            role: role,
            blocks: blocks,
          );
      TranscriptParagraphBlock paragraph(String text) =>
          TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text);
      when(() => agents.history).thenReturn([
        entry(Role.system, [paragraph('hidden')]),
        entry(Role.user, [paragraph('Rename Draft')]),
        entry(Role.assistant, [
          TranscriptReasoningBlock(id: TranscriptBlockId.v7(), text: 'hidden'),
          TranscriptToolCallBlock(
            id: TranscriptBlockId.v7(),
            stat: BlockStat(startedAt: DateTime(2026), endedAt: DateTime(2026)),
            toolCall: const ToolCallDefault(
              id: 'rename',
              name: 'rename_note',
              arguments: {'note': 'Draft'},
            ),
          ),
        ]),
        entry(Role.tool, [
          TranscriptToolCallResponseBlock(
            id: TranscriptBlockId.v7(),
            response: const ToolCallSucceeded(
              callId: 'rename',
              toolName: 'rename_note',
              content: 'Review',
            ),
          ),
        ]),
        entry(Role.assistant, [paragraph('Done')]),
      ]);
      send(3, 'session/load', {
        'sessionId': '123',
        'cwd': cwd,
        'mcpServers': [
          {
            'name': 'fresh',
            'command': 'notes',
            'args': <String>[],
            'env': <Object>[],
          },
        ],
      });
      for (final kind in [
        'user_message_chunk',
        'tool_call',
        'tool_call_update',
        'agent_message_chunk',
      ]) {
        final message = await read();
        expect(message['method'], 'session/update');
        expect(message['params'], containsPair('sessionId', '123'));
        expect(
          message['params'],
          containsPair('update', containsPair('sessionUpdate', kind)),
        );
        expect(jsonEncode(message), isNot(contains('hidden')));
      }
      expect((await read())['id'], 3);
      verify(() => sessions.prepare(any(), '123')).called(1);
      final specs =
          verify(
                () => sessions.open(any(), captureAny()),
              ).captured.single
              as List<McpServer>;
      expect(specs.single.name, 'fresh');
      verifyNever(() => agents.prompt(any()));
    },
  );

  test(
    'same-ID load uses new directory and MCP, then replays the final head once',
    () async {
      await start();
      clearInteractions(sessions);
      final target = Uri.base.resolve('other').toFilePath();
      final plan = AcpSessionPlan(target);
      final reopened = _Agents();
      when(() => reopened.conversationId).thenReturn('chat');
      when(
        () => reopened.sequencedEvents,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => sessions.prepare(target, 'chat'),
      ).thenAnswer((_) async => plan);
      when(() => sessions.close(next: plan)).thenAnswer((_) async {
        when(() => reopened.history).thenReturn([
          TranscriptEntry(
            id: TranscriptEntryId.v7(),
            role: Role.assistant,
            blocks: [
              TranscriptParagraphBlock(
                id: TranscriptBlockId.v7(),
                text: 'drained',
              ),
            ],
          ),
        ]);
      });
      when(
        () => sessions.open(plan, any()),
      ).thenAnswer((_) async => AcpConversation(reopened, sandbox));
      send(3, 'session/load', {
        'sessionId': 'chat',
        'cwd': target,
        'mcpServers': [
          {
            'name': 'new-tools',
            'command': 'notes',
            'args': <String>[],
            'env': <Object>[],
          },
        ],
      });
      expect(jsonEncode(await read()), contains('drained'));
      expect((await read())['id'], 3);
      verify(() => reopened.history).called(1);
      verifyNever(() => agents.history);
      final servers =
          verify(() => sessions.open(plan, captureAny())).captured.single
              as List<McpServer>;
      expect(servers.single.name, 'new-tools');
      expect(events.hasListener, isFalse);
    },
  );

  test('replacing a mixed session drops the old event subscription', () async {
    await start();
    final nextAgents = _Agents();
    final nextEvents = StreamController<TurnEvent>.broadcast();
    addTearDown(nextEvents.close);
    when(() => nextAgents.conversationId).thenReturn('second');
    when(() => nextAgents.sequencedEvents).thenAnswer(
      (_) => nextEvents.stream.map((event) => SessionTurnEvent(1, event)),
    );
    when(
      () => sessions.open(any(), any()),
    ).thenAnswer((_) async => AcpConversation(nextAgents, sandbox));
    send(3, 'session/new', {
      'cwd': cwd,
      'mcpServers': [
        {
          'name': 'local',
          'command': 'notes',
          'args': <String>[],
          'env': <Object>[],
        },
        for (final type in ['http', 'sse'])
          {
            'name': type,
            'type': type,
            'url': 'https://host/$type',
            'headers': <Object>[],
          },
      ],
    });
    expect((await read())['result'], containsPair('sessionId', 'second'));
    expect(events.hasListener, isFalse);
    events.add(const TurnText('late'));
    nextEvents
      ..add(const TurnText('first'))
      ..add(const TurnText('last'));
    for (final text in ['first', 'last']) {
      final update = await read();
      expect(jsonEncode(update), contains(text));
      expect(update['params'], containsPair('sessionId', 'second'));
    }
  });

  test('invalid IDs cannot replace an active session', () async {
    await start();
    when(
      () => sessions.prepare(any(), '../123'),
    ).thenThrow(acp.RequestError.invalidParams());
    send(3, 'session/load', {
      'sessionId': '../123',
      'cwd': cwd,
      'mcpServers': <Object>[],
    });
    expect(await read(), contains('error'));
    verify(() => sessions.close(next: any(named: 'next'))).called(1);
    prompt(4);
    await pumpEventQueue();
    events.add(const TurnFinished());
    expect((await read())['id'], 4);
  });

  const ask = FilesystemApproval(
    id: 'q',
    path: '/tmp/notes',
    shownPath: '/tmp/notes',
    reason: 'rename',
    identity: ToolCallIdentity(
      conversationId: 'session',
      agentId: 'primary',
      responseId: 'response',
      callId: 'call1',
    ),
  );

  void selectPermission(Map<String, dynamic> request, String optionId) {
    input.add(
      utf8.encode(
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': request['id'],
          'result': {
            'outcome': {'outcome': 'selected', 'optionId': optionId},
          },
        })}\n',
      ),
    );
  }

  const command = CommandApproval(
    id: 'c',
    identity: ToolCallIdentity(
      conversationId: 'session',
      agentId: 'child',
      responseId: 'response',
      callId: 'tool',
    ),
    reason: 'runtime',
    command: 'dart run',
    directory: '/work',
    exclusiveGpu: false,
  );

  test('does not send commands to a client without explicit opt-in', () async {
    await start();
    asks.add(command);
    await pumpEventQueue();
    verify(() => sandbox.approvalUnavailable('c')).called(1);
    verifyNever(() => sandbox.answerApproval(any(), allow: true));
  });

  for (final option in ['once-c', 'session', 'once-stale']) {
    test(
      'trusted client selecting $option is limited to this command',
      () async {
        when(() => sessions.open(any(), any())).thenAnswer(
          (_) async =>
              AcpConversation(agents, sandbox, allowUnsandboxedRequests: true),
        );
        await start();
        asks.add(command);
        final request = await read();
        final params = request['params'] as Map<String, dynamic>;
        expect(params['toolCall'].toString(), contains('dart run'));
        final options = (params['options'] as List)
            .cast<Map<String, dynamic>>();
        expect(options.map((item) => item['kind']), [
          'allow_once',
          'reject_once',
        ]);
        selectPermission(request, option);
        await pumpEventQueue();
        if (option == 'once-c') {
          verify(() => sandbox.answerApproval('c', allow: true)).called(1);
        } else {
          verify(() => sandbox.approvalUnavailable('c')).called(1);
          verifyNever(() => sandbox.answerApproval(any(), allow: true));
        }
      },
    );
  }

  test('an exact read describes scope and lasts a session', () async {
    await start();
    asks.add(
      const FilesystemApproval(
        id: 'read',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: 'child',
          responseId: 'response',
          callId: 'read',
        ),
        path: '/one',
        shownPath: '/one',
        reason: 'load',
        mode: AccessMode.read,
        kind: TargetKind.file,
        scope: GrantScope.session,
      ),
    );
    final request = await read();
    final text = request['params'].toString();
    expect(text, contains('read and execute only the file /one'));
    expect(text, contains('for this session'));
    expect(text, isNot(contains('write')));
    selectPermission(request, 'session');
    await pumpEventQueue();
    verify(() => sandbox.answerApproval('read', allow: true)).called(1);
  });

  test('the client can only select a session grant or denial', () async {
    await start();
    asks.add(ask);
    final request = await read();
    expect(request['method'], 'session/request_permission');
    final params = request['params'] as Map<String, dynamic>;
    expect(params['sessionId'], 'chat');
    final options = (params['options'] as List).cast<Map<String, dynamic>>();
    expect(
      options.map((option) => option['optionId']),
      unorderedEquals(['session', 'deny']),
    );
    selectPermission(request, 'persistent');
    await pumpEventQueue();
    verify(() => sandbox.approvalUnavailable(ask.id)).called(1);
    verifyNever(() => sandbox.answerApproval(any(), allow: true));
  });

  test(
    'an approving client cannot answer another connection’s identical ask',
    () async {
      await start();
      asks.add(ask);
      final outer = await read();
      expect(outer['method'], 'session/request_permission');

      final inner = _Sandbox();
      final pending = BehaviorSubject<ApprovalRequest?>.seeded(ask);
      when(() => inner.pendingApproval).thenAnswer((_) => pending.stream);
      final client = _Client();
      when(
        () => client.request<Map<String, dynamic>>(
          'session/request_permission',
          params: any<Object?>(named: 'params'),
          cancellation: any(named: 'cancellation'),
          stopWaitingOnCancel: true,
        ),
      ).thenAnswer(
        (_) async => {
          'outcome': {'outcome': 'selected', 'optionId': 'session'},
        },
      );
      final nested = AcpConversation(agents, inner);
      await nested.connect(client, replay: false);
      addTearDown(pending.close);
      addTearDown(nested.dispose);
      await pumpEventQueue();
      verify(() => inner.answerApproval(ask.id, allow: true)).called(1);
      verifyNever(
        () => sandbox.answerApproval(any(), allow: any(named: 'allow')),
      );
      selectPermission(outer, 'deny');
      await pumpEventQueue();
      verify(() => sandbox.answerApproval(ask.id, allow: false)).called(1);
      verifyNever(() => sandbox.answerApproval(any(), allow: true));
      verifyNever(() => inner.answerApproval(any(), allow: false));
    },
  );

  test(
    'a late answer cannot approve the same tool call in a new session',
    () async {
      await start();
      asks.add(ask);
      final previous = await read();
      expect(previous['method'], 'session/request_permission');

      final next = _Sandbox();
      final pending = BehaviorSubject<ApprovalRequest?>.seeded(null);
      addTearDown(pending.close);
      when(() => next.pendingApproval).thenAnswer((_) => pending.stream);
      when(
        () => sessions.open(any(), any()),
      ).thenAnswer((_) async => AcpConversation(agents, next));
      send(3, 'session/new', {'cwd': cwd, 'mcpServers': <Object>[]});
      var opened = await read();
      if (opened['method'] == r'$/cancel_request') opened = await read();
      expect(opened['id'], 3);
      expect(opened['result'], containsPair('sessionId', 'chat'));

      pending.add(ask);
      final current = await read();
      expect(current['method'], 'session/request_permission');
      expect(current['id'], isNot(previous['id']));
      selectPermission(previous, 'session');
      await pumpEventQueue();
      verifyNever(() => sandbox.answerApproval(any(), allow: true));
      verifyNever(
        () => next.answerApproval(any(), allow: any(named: 'allow')),
      );
      selectPermission(current, 'session');
      await pumpEventQueue();
      verify(() => next.answerApproval(ask.id, allow: true)).called(1);
      verifyNever(() => sandbox.answerApproval(any(), allow: true));
    },
  );

  test(
    'reports tool identity, approval and output before completion',
    () async {
      await start();
      prompt(3);
      await pumpEventQueue();
      events.add(
        const TurnCall(
          ToolCallDefault(
            id: 'call1',
            name: 'write',
            arguments: {'note': 'Draft'},
          ),
        ),
      );
      expect(jsonEncode(await read()), contains('Draft'));
      asks.add(ask);
      final request = await read();
      expect(request['method'], 'session/request_permission');
      expect(jsonEncode(request), contains('call1'));
      selectPermission(request, 'session');
      await pumpEventQueue();
      verify(() => sandbox.answerApproval('q', allow: true)).called(1);
      events
        ..add(
          const TurnReply(
            ToolCallSucceeded(
              callId: 'call1',
              toolName: 'write',
              content: 'renamed',
            ),
          ),
        )
        ..add(const TurnFinished());
      expect(jsonEncode(await read()), contains('renamed'));
      expect((await read())['id'], 3);
    },
  );

  test('cancel withdraws an approval and ignores its late answer', () async {
    await start();
    prompt(3);
    await pumpEventQueue();
    asks.add(ask);
    final request = await read();
    send(null, 'session/cancel', {'sessionId': 'chat'});
    var result = await read();
    if (result['method'] != null) result = await read();
    expect(result['result'], containsPair('stopReason', 'cancelled'));
    verify(() => sandbox.withdrawApproval(ask.id)).called(1);
    selectPermission(request, 'session');
    await pumpEventQueue();
    verifyNever(() => sandbox.answerApproval('q', allow: true));
    prompt(4);
    await pumpEventQueue();
    events.add(const TurnFinished());
    expect((await read())['id'], 4);
  });

  test('streams autonomous work and approvals between prompts', () async {
    await start();
    prompt(3);
    await pumpEventQueue();
    events.add(const TurnFinished());
    expect((await read())['id'], 3);
    events.add(const TurnText('background report'));
    expect(jsonEncode(await read()), contains('background report'));
    asks.add(ask);
    final request = await read();
    expect(request['method'], 'session/request_permission');
    selectPermission(request, 'deny');
    await pumpEventQueue();
    verify(() => sandbox.answerApproval(ask.id, allow: false)).called(1);
    events.add(const TurnFinished());
    prompt(4);
    await pumpEventQueue();
    events.add(const TurnStopped());
    final response = await read();
    expect(response['id'], 4);
    expect(response['result'], containsPair('stopReason', 'cancelled'));
  });

  test('denies a permission the client cannot answer', () async {
    await start();
    prompt(3);
    await pumpEventQueue();
    asks.add(ask);
    final request = await read();
    input.add(
      utf8.encode(
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': request['id'],
          'error': {'code': -32601, 'message': 'Unsupported'},
        })}\n',
      ),
    );
    await pumpEventQueue();
    verify(() => sandbox.approvalUnavailable('q')).called(1);
    events.add(const TurnFinished());
    expect((await read())['id'], 3);
  });

  test('disconnect cancels the active turn and releases the session', () async {
    await start();
    prompt(3);
    await pumpEventQueue();
    clearInteractions(sessions);
    await input.close();
    await connection.closed;
    await agent.dispose();
    verifyInOrder([() => agents.cancelPrompt(1), sessions.close]);
    await pumpEventQueue();
    expect(events.hasListener, isFalse);
    expect(asks.hasListener, isFalse);
  });

  test('disconnect during preparation never starts a replacement', () async {
    await start();
    clearInteractions(sessions);
    final plan = Completer<AcpSessionPlan>();
    when(() => sessions.prepare(any(), any())).thenAnswer((_) => plan.future);
    send(3, 'session/new', {'cwd': cwd, 'mcpServers': <Object>[]});
    await pumpEventQueue();
    await input.close();
    await connection.closed;
    final stopping = agent.dispose();
    expect(agent.dispose(), same(stopping));
    verify(sessions.disconnect).called(1);
    plan.complete(AcpSessionPlan(cwd));
    await stopping;
    verifyNever(() => sessions.open(any(), any()));
    verifyNever(() => agents.cancelPrompt(any()));
    verify(sessions.close).called(1);
    expect(events.hasListener, isFalse);
    expect(asks.hasListener, isFalse);
  });

  test('a late session cannot subscribe after disconnect', () async {
    await start();
    final opening = Completer<AcpConversation>();
    when(() => sessions.open(any(), any())).thenAnswer((_) => opening.future);
    send(3, 'session/new', {'cwd': cwd, 'mcpServers': <Object>[]});
    await pumpEventQueue();
    expect(events.hasListener, isFalse);
    clearInteractions(sessions);
    await input.close();
    await connection.closed;
    final stopping = agent.dispose();
    final lateAgents = _Agents();
    opening.complete(AcpConversation(lateAgents, sandbox));
    await stopping;
    verifyNever(() => lateAgents.sequencedEvents);
    verifyInOrder([sessions.disconnect, sessions.close]);
    expect(asks.hasListener, isFalse);
  });

  test('failed replay closes the new session before retrying', () async {
    await start();
    when(() => agents.history).thenThrow(StateError('failed history'));
    send(3, 'session/load', {
      'sessionId': '123',
      'cwd': cwd,
      'mcpServers': <Object>[],
    });
    expect(await read(), contains('error'));
    expect(events.hasListener, isFalse);
    expect(asks.hasListener, isFalse);
    send(4, 'session/new', {'cwd': cwd, 'mcpServers': <Object>[]});
    expect((await read())['result'], containsPair('sessionId', 'chat'));
  });

  test('rejects session replacement during a turn', () async {
    await start();
    prompt(3);
    send(4, 'session/new', {'cwd': cwd, 'mcpServers': <Object>[]});
    final rejected = await read();
    expect(rejected['id'], 4);
    expect(rejected, contains('error'));
    verify(() => sessions.close(next: any(named: 'next'))).called(1);
    events.add(const TurnFinished());
    expect((await read())['id'], 3);
  });

  test('checks remote descriptions before replacing the session', () async {
    await start();
    final server = {
      'type': 'http',
      'name': 'notes',
      'url': 'https://host/mcp',
      'headers': [
        {'name': 'Authorization', 'value': 'token'},
      ],
    };
    for (final invalid in [
      {...server, 'url': 'file:///tmp'},
      {
        ...server,
        'headers': [
          for (final key in ['X', 'x']) {'name': key, 'value': 'a'},
        ],
      },
    ]) {
      send(3, 'session/new', {
        'cwd': cwd,
        'mcpServers': [invalid],
      });
      expect(await read(), contains('error'));
    }
    verify(() => sessions.close(next: any(named: 'next'))).called(1);
    send(4, 'session/new', {
      'cwd': cwd,
      'mcpServers': [
        server,
        {...server, 'type': 'sse', 'name': 'old'},
      ],
    });
    expect(await read(), contains('result'));
    final opened =
        verify(() => sessions.open(any(), captureAny())).captured.last
            as List<McpServer>;
    expect((opened.last.transport as McpSse).headers, {
      'Authorization': 'token',
    });
    expect((opened.first.transport as McpHttp).headers, {
      'Authorization': 'token',
    });
  });

  test('rejects duplicate MCP names before starting a process', () async {
    send(1, 'initialize', {'protocolVersion': 1});
    await read();
    send(2, 'session/new', {
      'cwd': cwd,
      'mcpServers': [
        for (final command in ['a', 'b'])
          {
            'name': 'notes',
            'command': command,
            'args': <String>[],
            'env': <Object>[],
          },
      ],
    });
    expect(await read(), contains('error'));
    verifyNever(() => sessions.open(any(), any()));
  });

  test('rejects a relative workspace before opening anything', () async {
    send(1, 'initialize', {'protocolVersion': 1});
    await read();
    send(2, 'session/new', {'cwd': 'relative', 'mcpServers': <Object>[]});
    expect(await read(), contains('error'));
    verifyNever(() => sessions.open(any(), any()));
  });
}
