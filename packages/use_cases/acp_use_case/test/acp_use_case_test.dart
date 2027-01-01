import 'dart:async';

import 'package:acp_repository/acp_repository.dart';
import 'package:acp_use_case/acp_use_case.dart';
import 'package:agent_repository/agent_repository.dart' show SessionTurnEvent;
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

class _Peer extends Mock implements AcpRepository {}

void main() {
  late _Peer peer;
  late AcpUseCase session;
  late StreamController<SessionTurnEvent> events;
  const ask = FilesystemApproval(
    id: 'q',
    identity: ToolCallIdentity(
      conversationId: 'session',
      agentId: 'primary',
      responseId: 'response',
      callId: 'q',
    ),
    reason: 'save',
    path: '/out',
    shownPath: '/out',
  );
  const command = CommandApproval(
    id: 'c',
    identity: ToolCallIdentity(
      conversationId: 'session',
      agentId: 'primary',
      responseId: 'response',
      callId: 'tool',
    ),
    reason: 'build',
    command: 'make',
    directory: '/work',
    exclusiveGpu: false,
  );

  setUpAll(() {
    registerFallbackValue(const TurnFinished());
    registerFallbackValue(Future<void>.value());
  });
  setUp(() {
    peer = _Peer();
    events = StreamController.broadcast();
    session = AcpUseCase(peer, allowUnsandboxedRequests: false)
      ..listen(events.stream);
    when(() => peer.publish(any())).thenAnswer((_) async {});
    when(() => peer.userMessage(any())).thenAnswer((_) async {});
  });
  tearDown(() async {
    await session.dispose();
    await events.close();
  });

  test('replays only public messages and tools in order', () async {
    TranscriptEntry entry(Role role, TranscriptBlock block) => TranscriptEntry(
      id: TranscriptEntryId.v7(),
      role: role,
      blocks: [block],
    );
    TranscriptParagraphBlock paragraph(String text) =>
        TranscriptParagraphBlock(id: TranscriptBlockId.v7(), text: text);
    await session.replay([
      entry(Role.system, paragraph('hidden')),
      entry(Role.user, paragraph('lookup')),
      entry(
        Role.assistant,
        TranscriptToolCallBlock(
          id: TranscriptBlockId.v7(),
          stat: BlockStat(startedAt: DateTime(2026), endedAt: DateTime(2026)),
          toolCall: const ToolCallDefault(id: 'q', name: 'find', arguments: {}),
        ),
      ),
      entry(
        Role.tool,
        TranscriptToolCallResponseBlock(
          id: TranscriptBlockId.v7(),
          response: const ToolCallSucceeded(
            callId: 'q',
            toolName: 'find',
            content: 'yes',
          ),
        ),
      ),
      entry(Role.assistant, paragraph('done')),
    ]);
    verifyInOrder([
      () => peer.userMessage('lookup'),
      () => peer.publish(any(that: isA<TurnCall>())),
      () => peer.publish(any(that: isA<TurnReply>())),
      () => peer.publish(
        any(that: isA<TurnText>().having((e) => e.text, 'text', 'done')),
      ),
    ]);
    verifyNoMoreInteractions(peer);
  });

  test(
    'a prompt waits for ordered output and ignores unrelated endings',
    () async {
      const first = TurnText('one');
      const second = TurnText('two');
      final firstWritten = Completer<void>();
      when(() => peer.publish(first)).thenAnswer((_) => firstWritten.future);
      events.add(const SessionTurnEvent(1, TurnFinished()));
      final ending = session.expectTurn(2);
      expect(await session.expectTurn(2), isNull);
      events
        ..add(const SessionTurnEvent(1, first))
        ..add(const SessionTurnEvent(2, second))
        ..add(const SessionTurnEvent(3, TurnFinished()))
        ..add(const SessionTurnEvent(2, TurnStopped()));
      var done = false;
      unawaited(ending.then((_) => done = true));
      await pumpEventQueue();
      expect(done, isFalse);
      verifyNever(() => peer.publish(second));
      firstWritten.complete();
      expect(await ending, isA<TurnStopped>());
      verifyInOrder([() => peer.publish(first), () => peer.publish(second)]);
    },
  );

  test(
    'queued completions that predate admission cannot end a prompt',
    () async {
      events.add(const SessionTurnEvent(1, TurnStopped()));
      final ending = session.expectTurn(2);
      events.add(const SessionTurnEvent(2, TurnFinished()));
      expect(await ending, isA<TurnFinished>());
    },
  );

  test('rejected submissions release their waiter immediately', () async {
    final first = session.expectTurn(2);
    session.abandonTurn(2);
    expect(await first, isNull);
    final second = session.expectTurn(3);
    session.abandonTurn(2);
    events
      ..add(const SessionTurnEvent(2, TurnStopped()))
      ..add(const SessionTurnEvent(3, TurnFinished()));
    expect(await second, isA<TurnFinished>());
  });

  test('only the first terminal outcome settles a reserved response', () async {
    final prompt = session.expectTurn(2);
    events
      ..add(const SessionTurnEvent(8, TurnFinished()))
      ..add(
        const SessionTurnEvent(
          2,
          TurnErrored(
            TurnFailure(
              reason: AgentRunFailureReason.loopFailed,
              message: 'Could not save response',
            ),
          ),
        ),
      )
      ..add(const SessionTurnEvent(2, TurnFinished()));
    expect(await prompt, isA<TurnErrored>());
    final next = session.expectTurn(3);
    events
      ..add(const SessionTurnEvent(2, TurnFinished()))
      ..add(const SessionTurnEvent(3, TurnStopped()));
    expect(await next, isA<TurnStopped>());
  });

  test('disposing a session releases a pending turn and permission', () async {
    final pending = Completer<ApprovalAnswer>();
    when(
      () => peer.requestPermission(ask, cancelled: any(named: 'cancelled')),
    ).thenAnswer((_) => pending.future);
    final answer = session.ask(ask);
    final prompt = session.expectTurn(2);
    await session.dispose();
    expect(await prompt, isNull);
    expect(await answer, ApprovalAnswer.withdrawn);
    expect(events.hasListener, isFalse);
    expect(await session.expectTurn(2), isNull);
  });

  test('turn stream closure unblocks pending and future prompts', () async {
    final pending = session.expectTurn(2);
    await events.close();
    expect(await pending, isNull);
    expect(await session.expectTurn(2), isNull);
    await session.dispose();
    expect(events.hasListener, isFalse);
  });

  test('failed delivery closes the peer', () async {
    final error = StateError('disconnected');
    when(() => peer.publish(any())).thenThrow(error);
    events.add(const SessionTurnEvent(1, TurnText('output')));
    await pumpEventQueue();
    await session.dispose();
    verify(() => peer.abort(error)).called(1);
    expect(events.hasListener, isFalse);
  });

  test('command prompts require opt-in', () async {
    expect(await session.ask(command), ApprovalAnswer.unavailable);
    verifyZeroInteractions(peer);
    final trusted = AcpUseCase(peer, allowUnsandboxedRequests: true);
    when(
      () => peer.requestPermission(command, cancelled: any(named: 'cancelled')),
    ).thenAnswer((_) async => ApprovalAnswer.allowed);
    expect(await trusted.ask(command), ApprovalAnswer.allowed);
    await trusted.dispose();
  });

  test('late permission replies cannot target a replacement session', () async {
    final pending = Completer<ApprovalAnswer>();
    when(
      () => peer.requestPermission(ask, cancelled: any(named: 'cancelled')),
    ).thenAnswer((_) => pending.future);
    final answer = session.ask(ask);
    expect(session.withdraw(), ask.id);
    pending.complete(ApprovalAnswer.allowed);
    expect(await answer, ApprovalAnswer.withdrawn);
    expect(session.withdraw(), isNull);
  });

  test('the request expires even if the client never replies', () {
    fakeAsync((clock) {
      final pending = Completer<ApprovalAnswer>();
      when(
        () => peer.requestPermission(ask, cancelled: any(named: 'cancelled')),
      ).thenAnswer((_) => pending.future);
      ApprovalAnswer? answer;
      unawaited(session.ask(ask).then((value) => answer = value));
      clock.elapse(const Duration(minutes: 2));
      expect(answer, ApprovalAnswer.unavailable);
      pending.complete(ApprovalAnswer.allowed);
      clock.flushMicrotasks();
      expect(answer, ApprovalAnswer.unavailable);
      expect(clock.nonPeriodicTimerCount, 0);
    });
  });
}
