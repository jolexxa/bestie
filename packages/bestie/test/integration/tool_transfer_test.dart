import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tool_worker_pool/tool_worker_pool.dart';

class _Store extends Mock implements ConversationStore {}

JobOutcome _run(
  ToolWorkRequest request,
  IsolateRequestContext context,
) => JobSucceeded(
  '${request.invocation.identity.callId} '
  '${request.invocation.arguments['limit']}',
);

final _now = DateTime.utc(2027);

MessageEntry _entry(Role role, TranscriptBlock block) {
  final id = TranscriptEntryId.v7();
  return MessageEntry(
    id: id.value.uuid,
    timestamp: _now,
    responseId: 0,
    entry: TranscriptEntry(id: id, role: role, blocks: [block]),
  );
}

void main() {
  test(
    'an isolate receives the work while the host retains the session claim',
    () async {
      final store = _Store();
      final root = SessionRestored(
        session: SessionIdentity(
          id: 'chat',
          workingDirectory: '/work',
          createdAt: _now,
        ),
        revision: SessionRevision(
          id: 'root',
          version: 0,
          primaryId: 'p',
          operations: [],
        ),
        updatedAt: _now,
        draft: null,
        entries: {},
      );
      registerFallbackValue(
        SessionChange(
          session: root.session,
          revision: root.revision,
          updatedAt: _now,
        ),
      );
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      final session = AgenticSession(store: store, initial: root);
      addTearDown(session.close);
      final started = await session.beginTurn(
        agentId: 'p',
        messages: [
          _entry(
            Role.user,
            TranscriptParagraphBlock(
              id: TranscriptBlockId.v7(),
              text: 'search',
            ),
          ),
        ],
      );
      final turn = (started as TurnAdmitted).turn;
      const call = ToolCallDefault(
        id: 'query',
        name: 'search',
        arguments: {'limit': 3},
      );
      await turn.seal([
        _entry(
          Role.assistant,
          TranscriptToolCallBlock(
            id: TranscriptBlockId.v7(),
            toolCall: call,
            stat: BlockStat(startedAt: _now, endedAt: _now),
          ),
        ),
      ]);
      expect(turn.dispatch(call), isTrue);
      final identity = session.outputs.lookup('p', call.id)!.identity;
      final registration = session.claim(identity)!;
      addTearDown(registration.release);
      final pool = ToolWorkerPool(
        spawnWorker: () => ToolIsolateWorker.spawn(handler: _run),
        size: 1,
      );
      addTearDown(pool.close);
      final invocation = ToolCallInvocation(
        identity: identity,
        toolName: call.name,
        outputPath: 'output',
        maxOutputChars: 4000,
        arguments: call.arguments,
      );
      final job = pool.run(
        Future.value(ToolWorkReady(ToolWorkRequest(invocation))),
        dispatch: registration,
      );
      expect(
        await job.settled,
        isA<JobSucceeded>().having(
          (answer) => answer.content,
          'request',
          'query 3',
        ),
      );
      expect(registration.current, isTrue);
    },
  );
}
