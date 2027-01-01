import 'dart:async';
import 'dart:convert';

import 'package:acp_dart/acp_dart.dart' as acp;
import 'package:acp_repository/acp_repository.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _Client extends Mock implements acp.AppContext {}

void main() {
  late _Client client;
  late AcpRepository peer;
  late Completer<void> cancellation;

  setUp(() {
    client = _Client();
    peer = AcpRepository(client, sessionId: 'chat');
    cancellation = Completer<void>();
    when(
      () => client.notify('session/update', any<Object?>()),
    ).thenAnswer((_) async {});
  });

  test('only public content becomes a session update', () async {
    await peer.userMessage('hello');
    await peer.publish(const TurnText('reply'));
    await peer.publish(
      const TurnCall(
        ToolCallDefault(id: 'tool', name: 'lookup', arguments: {'key': 'x'}),
      ),
    );
    await peer.publish(
      const TurnToolProgress(
        'tool',
        JobProgress('Look up', completed: 1, total: 4),
      ),
    );
    await peer.publish(const TurnToolProgress('tool', JobProgress('Waiting')));
    await peer.publish(
      const TurnReply(
        ToolCallSucceeded(callId: 'tool', toolName: 'lookup', content: 'found'),
      ),
    );
    await peer.publish(
      const TurnReply(
        ToolCallFailed(
          callId: 'tool2',
          toolName: 'lookup',
          message: 'not found',
        ),
      ),
    );
    await peer.publish(const TurnFinished());
    final updates =
        verify(
          () => client.notify('session/update', captureAny<Object?>()),
        ).captured.cast<Map<String, dynamic>>().map((notification) {
          expect(notification['sessionId'], 'chat');
          return notification['update'] as Map<String, dynamic>;
        }).toList();
    expect(updates.map((update) => update['sessionUpdate']), [
      'user_message_chunk',
      'agent_message_chunk',
      'tool_call',
      ...List.filled(4, 'tool_call_update'),
    ]);
    expect(updates[0]['content'], containsPair('text', 'hello'));
    expect(updates[1]['content'], containsPair('text', 'reply'));
    expect(updates[2]['toolCallId'], 'tool');
    expect(updates[2]['rawInput'], {'key': 'x'});
    expect(updates[3]['title'], 'Look up 25%');
    expect(updates[4]['title'], 'Waiting');
    expect(updates[5]['rawOutput'], 'found');
    expect(updates[5]['status'], 'completed');
    expect(updates[6]['status'], 'failed');
    expect(updates[6]['toolCallId'], 'tool2');
  });

  const command = CommandApproval(
    id: 'q',
    identity: ToolCallIdentity(
      conversationId: 'session',
      agentId: 'worker',
      responseId: 'response',
      callId: 'tool',
    ),
    reason: 'build',
    command: 'make',
    directory: '/work',
    exclusiveGpu: false,
  );
  const file = FilesystemApproval(
    id: 'f',
    identity: ToolCallIdentity(
      conversationId: 'session',
      agentId: 'worker',
      responseId: 'response',
      callId: 'f',
    ),
    reason: 'save',
    path: '/work/\u001bpath',
    shownPath: '/work/\u001bpath',
    create: true,
    scope: GrantScope.session,
  );
  Future<Map<String, dynamic>> request() =>
      client.request<Map<String, dynamic>>(
        'session/request_permission',
        params: any<Object?>(named: 'params'),
        cancellation: cancellation.future,
        stopWaitingOnCancel: true,
      );

  test('command permission is bound to one request', () async {
    for (final selection in const {
      'once-q': ApprovalAnswer.allowed,
      'once-old': ApprovalAnswer.unavailable,
      'session': ApprovalAnswer.unavailable,
      'deny': ApprovalAnswer.declined,
    }.entries) {
      when(request).thenAnswer(
        (_) async => {
          'outcome': {'outcome': 'selected', 'optionId': selection.key},
        },
      );
      expect(
        await peer.requestPermission(command, cancelled: cancellation.future),
        selection.value,
      );
    }
  });

  test(
    'filesystem permission is session-only and escapes control characters',
    () async {
      late Map<String, dynamic> params;
      when(request).thenAnswer((invocation) async {
        params =
            jsonDecode(jsonEncode(invocation.namedArguments[#params]))
                as Map<String, dynamic>;
        return {
          'outcome': {'outcome': 'selected', 'optionId': 'session'},
        };
      });
      expect(
        await peer.requestPermission(file, cancelled: cancellation.future),
        ApprovalAnswer.allowed,
      );
      expect(params['sessionId'], 'chat');
      expect(params['toolCall'], containsPair('toolCallId', 'f'));
      expect(params['toolCall'].toString(), contains('Create directory'));
      expect(params.toString(), isNot(contains('\u001b')));
      expect(params.toString(), contains(r'\u001b'));
      expect(params['options'].toString(), contains('for this session'));
    },
  );

  test(
    'transport failures cannot authorize and the peer can be aborted',
    () async {
      final error = StateError('peer gone');
      when(request).thenThrow(error);
      expect(
        await peer.requestPermission(command, cancelled: cancellation.future),
        ApprovalAnswer.unavailable,
      );
      peer.abort(error);
      verify(() => client.close(error)).called(1);
    },
  );
}
