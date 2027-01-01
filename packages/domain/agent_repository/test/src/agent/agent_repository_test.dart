import 'dart:async';
import 'dart:typed_data';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import 'agent_test_support.dart';

void main() {
  setUpAll(registerFallbacks);

  late StreamController<AgentRuntimeEvent> events;
  late StreamController<ContextPoolSnapshot> pool;
  late StreamController<double> spend;
  late MockAgentRuntime runtime;
  late MockAgent agent;
  late ToolDefinitions toolDefinitions;
  late MockConversationStore store;
  late AgentRepository repo;

  AgentRepository buildRepository({AgentSessionData? history}) =>
      AgentRepository(
        history: history,
        workingDirectory: '/work',
        configuration: testAgentConfiguration,
        toolDefinitions: toolDefinitions,
        subagentToolDefinitions: toolDefinitions,
        conversationStore: store,
        layout: testLayout,
        subagentSystemPromptBuilder: const FixedSubagentSystemPromptBuilder(
          'subagent prompt',
        ),
        compactionPromptContentBuilder:
            const FixedCompactionPromptContentBuilder(
              testCompactionPromptContent,
            ),
      );

  setUp(() {
    events = StreamController<AgentRuntimeEvent>.broadcast();
    pool = StreamController<ContextPoolSnapshot>.broadcast();
    spend = StreamController<double>.broadcast();
    runtime = MockAgentRuntime();
    when(() => runtime.pool).thenAnswer((_) => pool.stream);
    when(() => runtime.spend).thenAnswer((_) => spend.stream);
    agent = MockAgent();
    when(
      () => runtime.disposeAgent(agent),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    when(() => agent.handle).thenReturn(agentHandle);
    when(() => agent.kind).thenReturn(AgentKind.primary);
    when(() => agent.events).thenAnswer((_) => events.stream);
    when(
      () => agent.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer((_) async => const RunAccepted());
    when(() => agent.cancel()).thenAnswer((_) async => const CancelAccepted());
    when(
      () => runtime.startPrimary(config: any(named: 'config')),
    ).thenAnswer((_) async => StartPrimaryStarted(agent));

    toolDefinitions = offering();

    store = MockConversationStore();
    when(() => store.save(any())).thenAnswer((_) async {});
    when(() => store.delete(any())).thenAnswer((_) async {});
    when(
      () => store.load(any(), agentId: any(named: 'agentId')),
    ).thenAnswer((_) async => null);

    repo = buildRepository();
  });

  tearDown(() async {
    await repo.dispose();
    if (!events.isClosed) await events.close();
    if (!pool.isClosed) await pool.close();
  });

  test(
    'clears history except the active primary and serializes a later load',
    () async {
      final id = repo.primary.transcript.conversationId;
      final done = Completer<ClearConversationsResult>();
      when(() => store.deleteOthers(keep: id)).thenAnswer((_) => done.future);
      final clearing = repo.clearOtherConversations();
      final loading = repo.load('123');
      await pumpEventQueue();
      verifyNever(() => store.load('123', agentId: primaryAgentSessionId));
      done.complete(const ConversationsCleared());
      expect(await clearing, isA<ConversationsCleared>());
      expect(await loading, isA<ConversationNotFound>());
      expect(repo.primary.transcript.conversationId, id);
    },
  );

  test(
    'switch availability spans binding and shutdown, including queued binds',
    () async {
      final changes = <bool>[];
      final sub = repo.modelSwitchAvailability.listen(changes.add);
      addTearDown(sub.cancel);
      final release = Completer<DisposeAgentResult>();
      when(() => runtime.disposeAgent(agent)).thenAnswer((_) => release.future);
      final first = repo.bindRuntime(runtime);
      final second = repo.bindRuntime(null);
      expect(repo.canSwitchModels, isFalse);
      await first;
      expect(repo.canSwitchModels, isFalse);
      release.complete(const DisposeAgentDisposed());
      await second;
      expect(repo.canSwitchModels, isTrue);
      final closing = repo.dispose();
      expect(repo.canSwitchModels, isFalse);
      await closing;
      expect(changes, [true, false, true, false]);
    },
  );

  test(
    'a cancelled turn blocks switching until the runtime acknowledges it',
    () async {
      await repo.bindRuntime(runtime);
      final cancelled = Completer<CancelResult>();
      when(() => agent.cancel()).thenAnswer((_) => cancelled.future);
      final changes = <bool>[];
      final sub = repo.modelSwitchAvailability.listen(changes.add);
      addTearDown(sub.cancel);
      repo.primary.submit('hello');
      events
        ..add(text('one'))
        ..add(text(' two'));
      await pump();
      expect(repo.canSwitchModels, isFalse);
      repo.primary.cancel();
      expect(repo.primary.conversationPhase, ConversationPhase.idle);
      expect(repo.canSwitchModels, isFalse);
      expect(await repo.modelSwitchAvailability.first, isFalse);
      cancelled.complete(const CancelAccepted());
      await pump();
      expect(repo.canSwitchModels, isTrue);
      expect(changes, [true, false, true]);
    },
  );

  test('only the exact pending request can accept its image', () async {
    await repo.dispose();
    toolDefinitions = offering(const [
      ToolDefinition(
        name: 'view_image',
        requirements: {ToolRequirement.imageInput},
        description: 'view',
        parameters: {},
        onProgress: 'reading',
        onSuccess: 'read',
        onError: 'failed',
      ),
    ]);
    repo = buildRepository();
    expect(repo.availableTools.value.definitions, isEmpty);
    final changes = expectLater(
      repo.availableTools.map((tools) => tools.definitions),
      emitsInOrder([isEmpty, toolDefinitions.definitions]),
    );
    when(() => runtime.supportsImages).thenReturn(true);
    await repo.bindRuntime(runtime, contextSize: 2048);
    await changes;
    expect(repo.availableTools.value.definitions.single.name, 'view_image');
    final call = repo.toolRequests.first;
    repo.primary.submit('read image');
    const imageCall = ToolCallDefault(
      id: 'call',
      name: 'view_image',
      arguments: {},
    );
    events
      ..add(
        AgentToolCallEmitted(
          timestamp: DateTime.utc(2026),
          agent: agentHandle,
          entryId: TranscriptEntryId.v7(),
          blockId: TranscriptBlockId.v7(),
          toolCall: imageCall,
        ),
      )
      ..add(
        AgentAtBreakpoint(
          timestamp: DateTime.utc(2026),
          agent: agentHandle,
          entry: null,
          toolCalls: const [imageCall],
        ),
      );
    final request = await call;
    request.report(const JobProgress('reading', completed: 1, total: 2));
    await pump();
    expect(
      repo.primary.state.timelineItems
          .whereType<ToolActivityTimelineItem>()
          .last
          .progress
          ?.fraction,
      0.5,
    );
    final image = PromptImage(Uint8List.fromList([255, 216, 255]));
    final pending = Completer<SaveImageResult>();
    final id = request.conversationId;
    when(() => store.saveImage(id, image)).thenAnswer((_) => pending.future);
    final accepting = repo.acceptImage(request, image);
    await pump();
    verify(() => store.saveImage(id, image)).called(1);
    repo.primary.cancel();
    pending.complete(
      const ImageSaved(
        ImageRef(digest: 'digest', mediaType: 'image/jpeg', byteCount: 3),
      ),
    );
    expect(await accepting, isA<ImageRequestExpired>());
    expect(await repo.acceptImage(request, image), isA<ImageRequestExpired>());
    verifyNever(() => store.saveImage(id, image));
  });

  test('load offers current context again and ignores old replies', () async {
    when(
      () => store.load('101', agentId: primaryAgentSessionId),
    ).thenAnswer((_) async => data([msgUser('old')]));
    await repo.bindRuntime(runtime);
    repo.updateContext(const ModelContextUpdate('sandbox', 1, 'preparing'));

    SubmissionContext submit() {
      repo.primary.submit('go');
      return verify(
            () => agent.run(
              any(),
              config: any(named: 'config'),
              snapshots: any(named: 'snapshots'),
              context: captureAny(named: 'context'),
              goal: any(named: 'goal'),
            ),
          ).captured.single
          as SubmissionContext;
    }

    final old = submit();
    final prior = old.pending(const []);
    old.accept(prior);
    repo.updateContext(const ModelContextUpdate('sandbox', 2, 'ready'));
    final replacement = old.pending([prior.single.id]);
    expect(await repo.load('101'), isA<ConversationLoaded>());
    await pump();
    final active = submit();
    old.accept(replacement);
    expect(old.pending(const []), isEmpty);
    final current = active.pending(const []).single;
    expect(current.id, isNot(replacement.single.id));
    expect(
      (current.blocks.single as TranscriptParagraphBlock).text,
      contains('ready'),
    );
  });

  group('construction', () {
    test('starts with a primary that has no agent to run turns', () {
      expect(repo.primary.canRunTurns, isFalse);
      expect(repo.primary.timeline.items, isEmpty);
      expect(repo.sessionFor(primaryAgentSessionId), same(repo.primary));
    });

    test('starts a conversation in the working directory', () {
      expect(repo.primary.transcript.workingDirectory, '/work');
    });
  });

  group('bindRuntime', () {
    test('spawns an agent and attaches it to the primary', () async {
      final primary = repo.primary;
      await repo.bindRuntime(runtime, contextSize: 2048);

      expect(repo.primary, same(primary));
      expect(repo.primary.canRunTurns, isTrue);
      verify(
        () => runtime.startPrimary(config: any(named: 'config')),
      ).called(1);
    });

    test('mints the agent with a create-only baseline config', () async {
      await repo.bindRuntime(
        runtime,
        contextSize: 2048,
        systemPrompt: 'system prompt',
      );

      final config =
          verify(
                () => runtime.startPrimary(config: captureAny(named: 'config')),
              ).captured.single
              as AgentConfig;
      expect(config.systemPrompt, 'system prompt');
      expect(config.sampling.seed, 0);
      expect(config.reasoningMode, 'auto');
    });

    test(
      'the primary conversation stream opens on the current state',
      () async {
        repo.primary.addNotice('welcome');

        final first = await repo.primaryConversationStream.first;

        expect(first, same(repo.primary.state));
      },
    );

    test('the primary conversation stream follows the primary', () async {
      final seen = <ConversationState>[];
      final sub = repo.primaryConversationStream.listen(seen.add);
      await pump();

      await repo.bindRuntime(runtime, contextSize: 2048);
      await pump();

      expect(seen.length, greaterThan(1));
      expect(seen.last, same(repo.primary.state));
      await sub.cancel();
    });

    test(
      'primaryConversationStream seeds, then follows the session it swaps to',
      () async {
        final seen = <ConversationState>[];
        final sub = repo.primaryConversationStream.listen(seen.add);
        await pump();

        expect(seen.single.conversationPhase, ConversationPhase.idle);

        await repo.bindRuntime(runtime, contextSize: 2048);
        await pump();

        expect(seen.length, greaterThan(1));
        await sub.cancel();
      },
    );

    test('a rejected start keeps the placeholder', () async {
      when(
        () => runtime.startPrimary(config: any(named: 'config')),
      ).thenAnswer(
        (_) async => const StartPrimaryRejected(
          reason: AgentRuntimeRejectionReason.busy,
        ),
      );

      expect(
        await repo.bindRuntime(runtime, contextSize: 2048),
        isA<RuntimeBindingFailed>(),
      );
      expect(repo.primary.canRunTurns, isFalse);
      when(
        () => runtime.startPrimary(config: any(named: 'config')),
      ).thenAnswer((_) async => StartPrimaryStarted(agent));
      expect(await repo.bindRuntime(runtime), isA<RuntimeBound>());
    });

    test('rebinding the same runtime does not re-spawn the agent', () async {
      await repo.bindRuntime(runtime, contextSize: 2048);
      await repo.bindRuntime(runtime, contextSize: 2048);

      expect(repo.primary.canRunTurns, isTrue);
      verify(
        () => runtime.startPrimary(config: any(named: 'config')),
      ).called(1);
    });

    test('clearing the runtime retires to a placeholder', () async {
      await repo.bindRuntime(runtime, contextSize: 2048);
      expect(repo.primary.canRunTurns, isTrue);

      await repo.bindRuntime(null);

      expect(repo.primary.canRunTurns, isFalse);
    });

    test(
      'carries the conversation across the placeholder → live swap',
      () async {
        repo.primary.addNotice('welcome');

        await repo.bindRuntime(runtime, contextSize: 2048);

        expect(
          repo.primary.timeline.items.whereType<NoticeTimelineItem>(),
          hasLength(1),
        );
      },
    );
  });

  group('conversations', () {
    test('lists what the store has saved', () async {
      final summary = ConversationSummary.fromSessionData(
        data([msgUser('hi')], id: 'c-9'),
      );
      when(() => store.summaries()).thenAnswer((_) async => [summary]);

      expect(await repo.conversations(), [summary]);
    });
  });

  group('primary conversation', () {
    MessageEntry toolCall(String callId, {String name = 'bash'}) =>
        MessageEntry(
          id: nextEid(),
          timestamp: DateTime.utc(2025),
          responseId: 1,
          entry: toolCallTE(callId, name: name),
        );

    test(
      'follows the conversation id as the primary moves between them',
      () async {
        when(
          () => store.load('101', agentId: primaryAgentSessionId),
        ).thenAnswer((_) async => data([msgUser('old')]));
        final seen = <String>[];
        final sub = repo.primaryConversationStream
            .map((_) => repo.primary.transcript.conversationId)
            .distinct()
            .listen(seen.add);
        await pump();
        final first = repo.primary.transcript.conversationId;

        // A change inside the conversation is not a move to another one.
        repo.primary.addNotice('welcome');
        await pump();
        await repo.load('101');
        await pump();
        repo.clear();
        await pump();

        expect(seen, [first, '101', repo.primary.transcript.conversationId]);
        expect(seen.toSet(), hasLength(3));
        await sub.cancel();
      },
    );

    test('lists the primary calls of one tool, newest first', () async {
      when(
        () => store.load('101', agentId: primaryAgentSessionId),
      ).thenAnswer(
        (_) async => data([
          toolCall('call-1'),
          toolCall('call-2', name: 'web'),
          toolCall('call-3'),
        ]),
      );
      await repo.load('101');

      final transcript = repo.primary.transcript;
      expect(transcript.toolCallIds(toolName: 'bash'), ['call-3', 'call-1']);
      expect(transcript.toolCallIds(toolName: 'web'), ['call-2']);
      expect(transcript.toolCallIds(toolName: 'none'), isEmpty);
    });

    MessageEntry toolResponse(
      String callId, {
      Contribution? contribution,
    }) => MessageEntry(
      id: nextEid(),
      timestamp: DateTime.utc(2025),
      responseId: 1,
      entry: TranscriptEntry(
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
              contribution: contribution,
            ),
          ),
        ],
      ),
    );

    test(
      'restoring a checkpoint preserves the unanswered tool exchange once',
      () async {
        final saved = data([
          msgUser('old'),
          msgAsst('done'),
          msgUser('inspect'),
          toolCall('call-1', name: 'web_fetch'),
          toolResponse('call-1'),
          CompactionEntry(
            id: nextEid(),
            timestamp: DateTime.utc(2025),
            summary: 'memory',
            tokensBefore: 60,
            retainedEntries: 3,
          ),
          msgAsst('answer'),
        ]);
        final restored = buildRepository(
          history: AgentSessionDataMapper.fromJson(saved.toJson()),
        );
        addTearDown(restored.dispose);
        final window = restored.primary.journal.transcript.activeWindow;
        expect(window.map((entry) => entry.role), [
          Role.system,
          Role.user,
          Role.assistant,
          Role.tool,
          Role.assistant,
        ]);
        expect(
          (window.first.blocks.single as TranscriptSummaryBlock).text,
          'memory',
        );
        expect(window[2].toolCallBlocks.single.toolCall.id, 'call-1');
        expect(window[3].toolResponseBlocks.single.response.callId, 'call-1');
        expect(
          (window.last.blocks.single as TranscriptParagraphBlock).text,
          'answer',
        );
        restored.primary.addNotice('updated');
        when(
          () => store.load('101', agentId: primaryAgentSessionId),
        ).thenAnswer((_) async => saved);
        final result = await AgentRepository.restore(
          store,
          '101',
          active: restored,
        );
        expect(result, isA<ConversationRestored>());
        verifyInOrder([
          () => store.save(any()),
          () => store.load('101', agentId: primaryAgentSessionId),
        ]);
      },
    );

    const stored = StoredOutputContribution(
      summary: 'a page',
      lines: 3,
      chars: 30,
    );

    test(
      'lists the primary calls that left a text record, newest first',
      () async {
        when(
          () => store.load('101', agentId: primaryAgentSessionId),
        ).thenAnswer(
          (_) async => data([
            toolCall('call-1', name: 'web_fetch'),
            toolResponse('call-1', contribution: stored),
            toolCall('call-2', name: 'web_fetch'),
            toolResponse(
              'call-2',
              contribution: const ExitContribution(status: ExitedWithCode(0)),
            ),
            toolCall('call-3', name: 'web_fetch'),
            toolResponse('call-3', contribution: stored),
          ]),
        );
        await repo.load('101');

        expect(repo.primary.transcript.recordedCallIds(), ['call-3', 'call-1']);
      },
    );

    test('lists no recorded calls when no response left a record', () async {
      when(
        () => store.load('101', agentId: primaryAgentSessionId),
      ).thenAnswer(
        (_) async => data([toolCall('call-1'), toolResponse('call-1')]),
      );
      await repo.load('101');

      expect(repo.primary.transcript.recordedCallIds(), isEmpty);
    });
  });

  group('load', () {
    test('a clear supersedes both reading and queued loads', () async {
      final reading = Completer<void>();
      final pending = Completer<AgentSessionData?>();
      when(() => store.load('101', agentId: primaryAgentSessionId)).thenAnswer(
        (_) {
          reading.complete();
          return pending.future;
        },
      );
      final loading = repo.load('101');
      final queued = repo.load('102');
      await reading.future;

      repo.clear();
      final fresh = repo.primary.transcript.conversationId;
      repo.primary.addNotice('new history');
      pending.complete(data([msgUser('stale')]));

      expect(await loading, isA<ConversationSuperseded>());
      expect(await queued, isA<ConversationSuperseded>());
      verifyNever(() => store.load('102', agentId: primaryAgentSessionId));
      expect(repo.primary.transcript.conversationId, fresh);
      expect(repo.primary.transcript.entries.single, isA<NoticeEntry>());
    });

    test('a refused rewind leaves successive loads in request order', () async {
      final pending = Completer<AgentSessionData?>();
      when(
        () => store.load('101', agentId: primaryAgentSessionId),
      ).thenAnswer((_) => pending.future);
      when(
        () => store.load('102', agentId: primaryAgentSessionId),
      ).thenAnswer((_) async => data([msgUser('second')], id: '102'));

      final first = repo.load('101');
      final second = repo.load('102');
      await pump();
      verifyNever(() => store.load('102', agentId: primaryAgentSessionId));
      expect(repo.rewindTo('missing'), isA<RewindTargetNotFound>());
      pending.complete(data([msgUser('first')]));

      expect(await first, isA<ConversationLoaded>());
      expect(await second, isA<ConversationLoaded>());
      expect(repo.primary.transcript.conversationId, '102');
    });

    test(
      'disposal waits for a pending read without adopting its result',
      () async {
        final pending = Completer<AgentSessionData?>();
        when(
          () => store.load('101', agentId: primaryAgentSessionId),
        ).thenAnswer((_) => pending.future);
        final current = repo.primary.journal;
        final loading = repo.load('101');
        await pump();
        final closing = repo.dispose();
        pending.complete(data([msgUser('stale')]));
        expect(await loading, isA<ConversationSuperseded>());
        await closing;
        expect(repo.primary.journal, same(current));
      },
    );

    test('rejects invalid IDs before accessing storage', () async {
      expect(await repo.load('../101'), isA<InvalidConversationId>());
      verifyNever(() => store.load(any(), agentId: any(named: 'agentId')));
    });

    test('keeps the current session when history is invalid', () async {
      final before = repo.primary.transcript.conversationId;
      for (final invalid in [data([], id: '102'), data([], agentId: 'other')]) {
        when(
          () => store.load('101', agentId: primaryAgentSessionId),
        ).thenAnswer((_) async => invalid);
        expect(await repo.load('101'), isA<ConversationUnreadable>());
      }
      when(
        () => store.load('101', agentId: primaryAgentSessionId),
      ).thenThrow(const FormatException());
      expect(await repo.load('101'), isA<ConversationUnreadable>());
      expect(repo.primary.transcript.conversationId, before);
    });

    test('swaps the saved conversation into the current session', () async {
      when(
        () => store.load('101', agentId: primaryAgentSessionId),
      ).thenAnswer((_) async => data([msgUser('old'), msgAsst('prior')]));

      expect(await repo.load('101'), isA<ConversationLoaded>());

      expect(repo.primary.transcript.conversationId, '101');
      expect(repo.primary.transcript.workingDirectory, '/elsewhere');
      expect(
        rowsOf(
          repo.primary.timeline.items,
        ).firstWhere((m) => m.role == Role.user).text,
        'old',
      );
    });

    test('reports a missing conversation and keeps the current one', () async {
      repo.primary.addNotice('welcome');
      final before = repo.primary.transcript.conversationId;

      expect(await repo.load('404'), isA<ConversationNotFound>());

      expect(repo.primary.transcript.conversationId, before);
      expect(repo.primary.timeline.items, hasLength(1));
    });
  });

  group('clear', () {
    test('resets the current session to a fresh conversation', () {
      repo.primary.addNotice('welcome');
      expect(
        repo.primary.timeline.items.whereType<NoticeTimelineItem>(),
        hasLength(1),
      );

      repo.clear();

      expect(repo.primary.timeline.items, isEmpty);
    });
  });

  group('rewindTo', () {
    late MessageEntry first;
    late MessageEntry second;

    setUp(() async {
      first = msgUser('first');
      second = msgUser('second', responseId: 2);
      when(
        () => store.load('101', agentId: primaryAgentSessionId),
      ).thenAnswer(
        (_) async => data([first, msgAsst('reply'), second, msgAsst('more')]),
      );
      await repo.load('101');
      clearInteractions(store);
    });

    test('a running primary cannot be truncated', () async {
      await repo.bindRuntime(runtime);
      repo.primary.submit('one more thing');
      await pump();
      final before = repo.primary.transcript.entries;
      expect(repo.rewindTo(first.id), isA<RewindUnavailable>());
      expect(repo.primary.transcript.entries, before);
    });

    test(
      'a late reload cannot undo a rewind within the same journal',
      () async {
        final reading = Completer<void>();
        final pending = Completer<AgentSessionData?>();
        when(
          () => store.load('101', agentId: primaryAgentSessionId),
        ).thenAnswer(
          (_) {
            reading.complete();
            return pending.future;
          },
        );
        final loading = repo.load('101');
        await reading.future;
        expect(repo.rewindTo(second.id), isA<Rewound>());
        pending.complete(data([first, msgAsst('reply'), second]));

        expect(await loading, isA<ConversationSuperseded>());
        expect(repo.primary.transcript.conversationId, '101');
        expect(rowsOf(repo.primary.timeline.items).map((row) => row.text), [
          'first',
          'reply',
        ]);
      },
    );

    test('cuts the history before the message and hands its text back', () {
      final result = repo.rewindTo(second.id);

      expect(
        result,
        isA<Rewound>().having((r) => r.message, 'message', 'second'),
      );
      expect(rowsOf(repo.primary.timeline.items).map((row) => row.text), [
        'first',
        'reply',
      ]);
      expect(repo.primary.transcript.conversationId, '101');
    });

    test('saves the truncated conversation', () async {
      repo.rewindTo(second.id);
      await pump();

      final saved =
          verify(() => store.save(captureAny())).captured.single
              as AgentSessionData;
      expect(saved.conversationId, '101');
      expect(saved.entries, hasLength(2));
    });

    test('persists an empty rewind under the same conversation id', () async {
      repo.rewindTo(first.id);
      await pump();

      expect(repo.primary.timeline.items, isEmpty);
      expect(repo.primary.transcript.conversationId, '101');
      final saved =
          verify(() => store.save(captureAny())).captured.single
              as AgentSessionData;
      expect(saved.conversationId, '101');
      expect(saved.entries, isEmpty);
      verifyNever(() => store.delete(any()));
    });

    test('survives a failed write', () async {
      when(() => store.save(any())).thenThrow(Exception('disk'));

      repo.rewindTo(second.id);
      await pump();

      expect(rowsOf(repo.primary.timeline.items), hasLength(2));
    });

    test(
      'a new prompt after an empty rewind cannot be deleted by a late write',
      () async {
        final writing = Completer<void>();
        when(() => store.save(any())).thenAnswer((_) => writing.future);
        repo.rewindTo(first.id);
        await pump();
        repo.primary.journal.append(msgUser('edited'));
        writing.complete();
        await repo.primary.journal.flush();
        final saves = verify(
          () => store.save(captureAny()),
        ).captured.cast<AgentSessionData>();
        expect(saves.map((save) => save.conversationId), ['101', '101']);
        expect(saves.first.entries, isEmpty);
        expect(saves.last.entries, hasLength(1));
        verifyNever(() => store.delete(any()));
      },
    );

    test('refuses an assistant message and keeps the history', () {
      final reply = repo.primary.transcript.entries[1];

      expect(repo.rewindTo(reply.id), isA<RewindTargetNotFound>());

      expect(rowsOf(repo.primary.timeline.items), hasLength(4));
      verifyNever(() => store.save(any()));
    });

    test('refuses an unknown id', () {
      expect(repo.rewindTo('nope'), isA<RewindTargetNotFound>());
    });

    test('abandons no calls when the cut holds none', () async {
      final abandoned = <ToolCallsAbandoned>[];
      final subscription = repo.abandonedCalls.listen(abandoned.add);
      addTearDown(subscription.cancel);

      repo.rewindTo(second.id);
      await pump();

      expect(abandoned, isEmpty);
    });

    test('refuses a follow-up that joined a turn under way', () async {
      final joined = msgUser('and also');
      when(
        () => store.load('102', agentId: primaryAgentSessionId),
      ).thenAnswer(
        (_) async => data([first, msgAsst('reply'), joined], id: '102'),
      );
      await repo.load('102');

      expect(repo.previewRewind(joined.id), isNull);
      expect(repo.rewindTo(joined.id), isA<RewindTargetNotFound>());
      expect(rowsOf(repo.primary.timeline.items), hasLength(3));
    });

    group('with jobs in the cut', () {
      MessageEntry calling(String callId, {required int responseId}) =>
          MessageEntry(
            id: nextEid(),
            timestamp: DateTime.utc(2025),
            responseId: responseId,
            entry: toolCallTE(callId),
          );

      JobReportEntry reporting(String callId, {required int responseId}) =>
          JobReportEntry(
            id: nextEid(),
            timestamp: DateTime.utc(2025),
            responseId: responseId,
            reports: [deliveredReport(callId)],
          );

      AgentMessageEntry messaging(String from, {required int responseId}) =>
          AgentMessageEntry(
            id: nextEid(),
            timestamp: DateTime.utc(2025),
            responseId: responseId,
            messages: [
              AgentMessage(
                from: from,
                name: const AgentName('SUB'),
                body: const TextBody('hi'),
              ),
            ],
          );

      setUp(() async {
        when(
          () => store.load('103', agentId: primaryAgentSessionId),
        ).thenAnswer(
          (_) async => data([
            first,
            calling('kept', responseId: 1),
            second,
            reporting('kept', responseId: 3),
            messaging('kept', responseId: 3),
            calling('cut', responseId: 2),
            reporting('cut', responseId: 4),
            messaging('cut', responseId: 4),
          ], id: '103'),
        );
        await repo.load('103');
      });

      test('previews what the cut would take without cutting', () {
        final preview = repo.previewRewind(second.id)!;

        expect(preview.entryId, second.id);
        expect(preview.message, 'second');
        expect(preview.toolCallIds, ['cut']);
        expect(preview.followUps.map((followUp) => followUp.source), [
          'kept',
          'kept',
          'cut',
          'cut',
        ]);
        expect(preview.followUps[1], isA<AgentMessageFollowUp>());
        expect(repo.primary.transcript.entries, hasLength(8));
      });

      JobRunningInBackground job(String callId) => JobRunningInBackground(
        conversationId: '103',
        agentId: primaryAgentSessionId,
        callId: callId,
        toolName: 'bash',
      );

      test('only live jobs removed by this cut require confirmation', () async {
        repo
          ..noteRunningInBackground(job('kept'))
          ..noteRunningInBackground(job('cut'));
        final before = repo.primary.transcript.entries;
        final prompt = repo.rewindTo(second.id) as RewindConfirmation;
        expect(prompt.jobs, {
          primaryAgentSessionId: {'cut'},
        });
        expect(prompt.jobCount, 1);
        expect(repo.primary.transcript.entries, before);
        expect(
          repo.rewindTo(first.id, confirmed: prompt),
          isA<RewindConfirmation>(),
        );
        expect(repo.rewindTo(second.id, confirmed: prompt), isA<Rewound>());
        expect((await repo.abandonedCalls.first).callIds, ['cut']);
        expect((repo.rewindTo(first.id) as RewindConfirmation).jobs, {
          primaryAgentSessionId: {'kept'},
        });
      });

      test('a model reload keeps jobs in the rewind warning', () async {
        await repo.bindRuntime(runtime);
        repo.noteRunningInBackground(job('cut'));
        await repo.bindRuntime(null);
        await repo.bindRuntime(runtime);

        final warning = repo.rewindTo(second.id) as RewindConfirmation;
        expect(warning.jobs, {
          primaryAgentSessionId: {'cut'},
        });
      });

      test('a queued result from an earlier call survives a rewind', () {
        repo.primary.followUps.add(
          JobReportFollowUp(deliveredReport('earlier')),
        );
        repo.rewindTo(second.id);
        expect(
          repo.primary.followUps.state.waiting.map((item) => item.source),
          ['kept', 'kept', 'earlier'],
        );
      });

      test('puts reports and messages back in the queue when their call '
          'survives', () {
        repo.rewindTo(second.id);

        final waiting = repo.primary.followUps.state.waiting;
        expect(waiting.map((followUp) => followUp.source), ['kept', 'kept']);
        expect(waiting.last, isA<AgentMessageFollowUp>());
      });

      test('drops what a cut call sends, now and when it comes again', () {
        repo
          ..rewindTo(second.id)
          ..deliverReport(jobReport('cut'))
          ..primary.deliver(
            const AgentMessageFollowUp(
              AgentMessage(
                from: 'cut',
                name: AgentName('CUT'),
                body: TextBody('x'),
              ),
            ),
          );

        expect(
          repo.primary.followUps.state.waiting.map(
            (followUp) => followUp.source,
          ),
          ['kept', 'kept'],
        );
      });

      test('abandons the cut calls to the tool system', () async {
        repo.rewindTo(second.id);

        final abandoned = await repo.abandonedCalls.first;
        expect(abandoned.conversationId, '103');
        expect(abandoned.agentId, primaryAgentSessionId);
        expect(abandoned.callIds, ['cut']);
      });

      test('what is put back waits for the next message', () async {
        await repo.bindRuntime(runtime, contextSize: 2048);
        repo
          ..rewindTo(second.id)
          ..deliverReport(jobReport('cut'));
        await pump();

        verifyNever(
          () => agent.run(
            any(),
            config: any(named: 'config'),
            snapshots: any(named: 'snapshots'),
            context: any(named: 'context'),
            goal: any(named: 'goal'),
          ),
        );

        repo.primary.submit('second, edited');
        await pump();

        final handed =
            verify(
                  () => agent.run(
                    captureAny(),
                    config: any(named: 'config'),
                    snapshots: any(named: 'snapshots'),
                    context: any(named: 'context'),
                    goal: any(named: 'goal'),
                  ),
                ).captured.single
                as Transcript;
        expect(handed.entries.map((entry) => entry.role), [
          Role.user,
          Role.assistant,
          Role.user,
          Role.user,
          Role.user,
        ]);
        expect(
          repo.primary.transcript.entries
              .skip(2)
              .map((entry) => entry.runtimeType),
          [JobReportEntry, AgentMessageEntry, MessageEntry],
        );
      });
    });
  });

  test(
    'exposes empty roster, pool stream, and null stats before a pool snapshot',
    () {
      expect(repo.subagents, isEmpty);
      expect(repo.subagentsStream, isA<Stream<List<SubagentSummary>>>());
      expect(repo.poolStream, isA<Stream<ContextPoolSnapshot>>());
      expect(repo.toolRequests, isA<Stream<ToolCallRequest>>());
      expect(repo.statsFor(primaryAgentSessionId), isNull);
    },
  );

  test('delivers a settled report to the live primary', () async {
    await repo.bindRuntime(runtime, contextSize: 2048);
    clearInteractions(agent);

    repo.deliverReport(
      JobReport(
        conversationId: repo.primary.transcript.conversationId,
        agentId: primaryAgentSessionId,
        callId: 'call',
        toolName: 'bash',
        arguments: const {},
        outcome: const JobSucceeded('done'),
        outstanding: 0,
      ),
    );
    await pump();

    verify(
      () => agent.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
        goal: any(named: 'goal'),
      ),
    ).called(1);
  });

  test('exposes the configuration it was last handed', () {
    const revised = AgentConfiguration(
      compactionRatio: 0.5,
      maxToolCallCharacters: 123,
    );

    repo.configuration = revised;

    expect(repo.configuration, revised);
  });

  test('ignores reports and stop requests for unknown subagents', () {
    repo
      ..deliverReport(
        const JobReport(
          conversationId: 'conversation',
          agentId: 'missing',
          callId: 'call',
          toolName: 'subagent',
          arguments: {},
          outcome: JobSucceeded('done'),
          outstanding: 0,
        ),
      )
      ..endSubagent('missing');

    expect(repo.subagents, isEmpty);
  });

  group('noteRunningInBackground', () {
    JobRunningInBackground job({String agentId = primaryAgentSessionId}) =>
        JobRunningInBackground(
          conversationId: repo.primary.transcript.conversationId,
          agentId: agentId,
          callId: 'call-1',
          toolName: 'bash',
          labelTemplate: r'Running ${command}',
          labelArguments: const {'command': 'sleep 30'},
        );

    BackgroundJobTimelineItem? rowOn(AgentSession session) => session
        .timeline
        .items
        .whereType<BackgroundJobTimelineItem>()
        .singleOrNull;

    test('gives the agent a row for the job, as it was labeled', () {
      repo.noteRunningInBackground(job());

      final row = rowOn(repo.primary)!;
      expect(row.job.callId, 'call-1');
      expect(row.job.labelTemplate, r'Running ${command}');
      expect(row.job.labelArguments, {'command': 'sleep 30'});
      // Still going: nothing has reported yet.
      expect(row.settled, isNull);
    });

    test('forwards every charge the bound runtime reports', () async {
      final charges = <double>[];
      repo.spendStream.listen(charges.add);
      await repo.bindRuntime(runtime);

      spend.add(0.25);
      await pumpEventQueue();

      expect(charges, [0.25]);

      await repo.bindRuntime(null);
      spend.add(0.5);
      await pumpEventQueue();

      expect(charges, [0.25]);
    });

    test('keeps the row out of what the model reads', () {
      // The model was already told in the call's own response.
      repo.noteRunningInBackground(job());

      // Persisted, so the row survives a reload — but absent from the prompt.
      expect(repo.primary.transcript.entries, hasLength(1));
      expect(repo.primary.transcript.transcript.entries, isEmpty);
      expect(rowOn(repo.primary), isNotNull);
    });

    test('ignores a job for an agent that is gone', () {
      repo.noteRunningInBackground(job(agentId: 'missing'));

      expect(rowOn(repo.primary), isNull);
    });
  });

  test('projects primary pool occupancy into context stats', () async {
    await repo.bindRuntime(runtime, contextSize: 100);
    pool.add(
      const ContextPoolSnapshot(
        contextSize: 100,
        reservedClaims: 7,
        leases: [
          PoolLeaseOccupancy(
            handle: agentHandle,
            residentTokens: 12,
            claimTokens: 0,
          ),
        ],
      ),
    );
    await pump();

    final stats = repo.statsFor(primaryAgentSessionId);
    expect(stats?.budgetTokens, 100);
    expect(stats?.cachedTokens, 19);
  });

  test('does not project stats for an agent absent from the pool', () async {
    await repo.bindRuntime(runtime, contextSize: 100);
    pool.add(
      const ContextPoolSnapshot(
        contextSize: 100,
        reservedClaims: 0,
        leases: [
          PoolLeaseOccupancy(
            handle: subagentHandle,
            residentTokens: 12,
            claimTokens: 20,
          ),
        ],
      ),
    );
    await pump();

    expect(repo.statsFor(primaryAgentSessionId), isNull);
  });

  test('projects a subagent lease without primary reserved claims', () async {
    final subagent = MockAgent();
    when(() => subagent.handle).thenReturn(subagentHandle);
    when(() => subagent.kind).thenReturn(AgentKind.subagent);
    when(() => subagent.events).thenAnswer((_) => const Stream.empty());
    when(
      () => subagent.run(
        any(),
        config: any(named: 'config'),
        snapshots: any(named: 'snapshots'),
        context: any(named: 'context'),
        goal: any(named: 'goal'),
      ),
    ).thenAnswer((_) async => const RunAccepted());
    when(subagent.cancel).thenAnswer((_) async => const CancelAccepted());
    when(
      () => runtime.startSubagent(
        config: any(named: 'config'),
        label: any(named: 'label'),
      ),
    ).thenAnswer((_) async => StartSubagentStarted(subagent));
    when(
      () => runtime.disposeAgent(subagent),
    ).thenAnswer((_) async => const DisposeAgentDisposed());
    await repo.bindRuntime(runtime, contextSize: 100);
    await repo.startSubagent(
      parent: primaryAgentSessionId,
      id: 'call',
      name: const AgentName('SUB'),
      prompt: 'Investigate',
    );
    pool.add(
      const ContextPoolSnapshot(
        contextSize: 100,
        reservedClaims: 7,
        leases: [
          PoolLeaseOccupancy(
            handle: subagentHandle,
            residentTokens: 12,
            claimTokens: 40,
          ),
        ],
      ),
    );
    await pump();
    expect(repo.subagents.single.id, 'call');
    expect(repo.canSwitchModels, isFalse);
    expect(repo.statsFor('call')?.cachedTokens, 12);
    expect(repo.sessionFor('call')?.maxOutputChars, 112);
  });

  group('tool output room', () {
    test('starts optimistic before the pool has been read', () {
      expect(repo.primary.maxOutputChars, testMaxToolCallCharacters);
    });

    test('narrows the primary as the pool fills', () async {
      await repo.bindRuntime(runtime, contextSize: 100);
      pool.add(
        const ContextPoolSnapshot(
          contextSize: 100,
          reservedClaims: 7,
          leases: [
            PoolLeaseOccupancy(
              handle: agentHandle,
              residentTokens: 12,
              claimTokens: 0,
            ),
          ],
        ),
      );
      await pump();

      expect(repo.primary.maxOutputChars, 324);
    });

    test('caps at the configured ceiling when context is plentiful', () async {
      repo.configuration = const AgentConfiguration(
        compactionRatio: testCompactionRatio,
        maxToolCallCharacters: 900,
      );
      await repo.bindRuntime(runtime, contextSize: 100000);
      pool.add(
        const ContextPoolSnapshot(
          contextSize: 100000,
          reservedClaims: 0,
          leases: [
            PoolLeaseOccupancy(
              handle: agentHandle,
              residentTokens: 100,
              claimTokens: 0,
            ),
          ],
        ),
      );
      await pump();

      expect(repo.primary.maxOutputChars, 900);
    });

    test('lowering the ceiling applies without a new pool reading', () async {
      await repo.bindRuntime(runtime, contextSize: 100000);
      pool.add(
        const ContextPoolSnapshot(
          contextSize: 100000,
          reservedClaims: 0,
          leases: [
            PoolLeaseOccupancy(
              handle: agentHandle,
              residentTokens: 100,
              claimTokens: 0,
            ),
          ],
        ),
      );
      await pump();
      expect(repo.primary.maxOutputChars, testMaxToolCallCharacters);

      repo.configuration = const AgentConfiguration(
        compactionRatio: testCompactionRatio,
        maxToolCallCharacters: 600,
      );

      expect(repo.primary.maxOutputChars, 600);
    });

    test('a ceiling above the free context does not invent room', () async {
      repo.configuration = const AgentConfiguration(
        compactionRatio: testCompactionRatio,
        maxToolCallCharacters: 32000,
      );
      await repo.bindRuntime(runtime, contextSize: 100);
      pool.add(
        const ContextPoolSnapshot(
          contextSize: 100,
          reservedClaims: 0,
          leases: [
            PoolLeaseOccupancy(
              handle: agentHandle,
              residentTokens: 20,
              claimTokens: 0,
            ),
          ],
        ),
      );
      await pump();

      expect(repo.primary.maxOutputChars, 320);
    });

    test('leaves no room once the pool is full', () async {
      await repo.bindRuntime(runtime, contextSize: 100);
      pool.add(
        const ContextPoolSnapshot(
          contextSize: 100,
          reservedClaims: 0,
          leases: [
            PoolLeaseOccupancy(
              handle: agentHandle,
              residentTokens: 100,
              claimTokens: 0,
            ),
          ],
        ),
      );
      await pump();

      expect(repo.primary.maxOutputChars, 0);
    });

    test('keeps the last reading for a session the pool omits', () async {
      await repo.bindRuntime(runtime, contextSize: 100);
      pool.add(
        const ContextPoolSnapshot(
          contextSize: 100,
          reservedClaims: 0,
          leases: [
            PoolLeaseOccupancy(
              handle: agentHandle,
              residentTokens: 20,
              claimTokens: 0,
            ),
          ],
        ),
      );
      await pump();
      pool.add(
        const ContextPoolSnapshot(
          contextSize: 100,
          reservedClaims: 0,
          leases: [],
        ),
      );
      await pump();

      expect(repo.primary.maxOutputChars, 320);
    });
  });

  group('surviving a runtime swap', () {
    test('parking a live primary commits the turn it had in flight', () async {
      await repo.bindRuntime(runtime, contextSize: 2048);
      repo.primary.submit('asked mid-reload');
      events.add(
        AgentTextDelta(
          timestamp: DateTime.utc(2025),
          agent: agentHandle,
          entryId: TranscriptEntryId.v7(),
          blockId: TranscriptBlockId.v7(),
          text: 'partial answer',
        ),
      );
      await pump();

      // What a reload does: drop the runtime before its handle is torn down.
      await repo.bindRuntime(null);

      final saved =
          verify(() => store.save(captureAny())).captured.last
              as AgentSessionData;
      final texts = saved.entries.whereType<MessageEntry>().map(
        (entry) => entry.entry.blocks
            .whereType<TranscriptParagraphBlock>()
            .map((block) => block.text)
            .join(),
      );
      expect(texts, ['asked mid-reload', 'partial answer']);
    });

    test('the parked primary carries the committed history forward', () async {
      await repo.bindRuntime(runtime, contextSize: 2048);
      repo.primary.submit('asked mid-reload');
      await pump();

      await repo.bindRuntime(null);

      expect(repo.primary.canRunTurns, isFalse);
      expect(
        rowsOf(repo.primary.timeline.items).single.text,
        'asked mid-reload',
      );
    });
  });

  group('dispose', () {
    test(
      'successive repositories share one runtime but release their own leases',
      () async {
        expect(await repo.bindRuntime(runtime), isA<RuntimeBound>());
        await repo.dispose();
        final next = buildRepository();
        expect(await next.bindRuntime(runtime), isA<RuntimeBound>());
        await next.dispose();
        verifyInOrder([
          () => runtime.startPrimary(config: any(named: 'config')),
          () => runtime.disposeAgent(agent),
          () => runtime.startPrimary(config: any(named: 'config')),
          () => runtime.disposeAgent(agent),
        ]);
        verifyNever(() => runtime.dispose());
      },
    );

    test('detachment waits for late worker admission and disposal', () async {
      await repo.bindRuntime(runtime);
      final pending = Completer<StartSubagentResult>();
      final child = MockAgent();
      final disposed = Completer<DisposeAgentResult>();
      when(
        () => runtime.startSubagent(
          config: any(named: 'config'),
          label: any(named: 'label'),
        ),
      ).thenAnswer((_) => pending.future);
      when(
        () => runtime.disposeAgent(child),
      ).thenAnswer((_) => disposed.future);
      final starting = repo.startSubagent(
        parent: primaryAgentSessionId,
        id: 'call',
        name: const AgentName('SUB'),
        prompt: 'Investigate',
      );
      expect(repo.canSwitchModels, isFalse);
      final detaching = repo.bindRuntime(null);
      await pump();
      verifyNever(() => runtime.disposeAgent(agent));
      pending.complete(StartSubagentStarted(child));
      await pump();
      verifyNever(() => runtime.disposeAgent(agent));
      expect(repo.hasOutstandingWork, isTrue);
      disposed.complete(const DisposeAgentDisposed());
      expect(await starting, isA<SubagentRejected>());
      expect(await detaching, isA<RuntimeDetached>());
      expect(repo.subagents, isEmpty);
      verifyInOrder([
        () => runtime.disposeAgent(child),
        () => runtime.disposeAgent(agent),
      ]);
      verifyNever(() => child.events);
    });

    test('a late primary is released without attachment', () async {
      final pending = Completer<StartPrimaryResult>();
      when(
        () => runtime.startPrimary(config: any(named: 'config')),
      ).thenAnswer((_) => pending.future);
      final binding = repo.bindRuntime(runtime);
      await pump();
      final closing = repo.dispose();
      pending.complete(StartPrimaryStarted(agent));
      await closing;
      expect(await binding, isA<RuntimeDetached>());
      verifyNever(() => agent.events);
      verify(() => runtime.disposeAgent(agent)).called(1);
    });

    test('release waits for cancellation to settle', () async {
      final cancelled = Completer<CancelResult>();
      when(() => agent.cancel()).thenAnswer((_) => cancelled.future);
      await repo.bindRuntime(runtime);
      repo.primary.submit('hello');
      await pump();
      final closing = repo.dispose();
      await pump();
      verifyNever(() => runtime.disposeAgent(agent));
      cancelled.complete(const CancelAccepted());
      await closing;
      verify(() => runtime.disposeAgent(agent)).called(1);
    });

    test('a failed shutdown keeps its lease for a shared retry', () async {
      await repo.bindRuntime(runtime);
      when(() => runtime.disposeAgent(agent)).thenAnswer(
        (_) async => const DisposeAgentRejected(
          reason: AgentRuntimeRejectionReason.schedulerFailure,
        ),
      );
      final first = repo.dispose();
      expect(repo.dispose(), same(first));
      expect(await first, isA<RuntimeBindingFailed>());
      when(
        () => runtime.disposeAgent(agent),
      ).thenAnswer((_) async => const DisposeAgentDisposed());
      expect(await repo.dispose(), isA<RuntimeDetached>());
      expect(await repo.dispose(), isA<RuntimeDetached>());
      verify(() => runtime.disposeAgent(agent)).called(2);
    });

    test(
      'an uncertain primary open prevents rebinding until reconciled',
      () async {
        when(
          () => runtime.startPrimary(config: any(named: 'config')),
        ).thenAnswer(
          (_) async => StartPrimaryRejected(
            reason: AgentRuntimeRejectionReason.schedulerFailure,
            pendingRelease: agent,
          ),
        );
        expect(await repo.bindRuntime(runtime), isA<RuntimeBindingFailed>());
        expect(repo.canSwitchModels, isFalse);
        expect(await repo.bindRuntime(null), isA<RuntimeDetached>());
        expect(repo.canSwitchModels, isTrue);
        verify(() => runtime.disposeAgent(agent)).called(1);
      },
    );

    test(
      'worker cleanup must complete before the primary can detach',
      () async {
        await repo.bindRuntime(runtime);
        final child = MockAgent();
        when(
          () => runtime.startSubagent(
            config: any(named: 'config'),
            label: any(named: 'label'),
          ),
        ).thenAnswer(
          (_) async => StartSubagentRejected(
            reason: AgentRuntimeRejectionReason.schedulerFailure,
            pendingRelease: child,
          ),
        );
        when(() => runtime.disposeAgent(child)).thenAnswer(
          (_) async => const DisposeAgentRejected(
            reason: AgentRuntimeRejectionReason.schedulerFailure,
          ),
        );
        expect(
          await repo.startSubagent(
            parent: primaryAgentSessionId,
            id: 'call',
            name: const AgentName('SUB'),
            prompt: 'Investigate',
          ),
          isA<SubagentRejected>(),
        );
        expect(repo.canSwitchModels, isFalse);
        expect(await repo.bindRuntime(null), isA<RuntimeBindingFailed>());
        verifyNever(() => runtime.disposeAgent(agent));
        when(
          () => runtime.disposeAgent(child),
        ).thenAnswer((_) async => const DisposeAgentDisposed());
        expect(await repo.bindRuntime(null), isA<RuntimeDetached>());
        verifyInOrder([
          () => runtime.disposeAgent(child),
          () => runtime.disposeAgent(child),
          () => runtime.disposeAgent(agent),
        ]);
        expect(repo.canSwitchModels, isTrue);
      },
    );

    test('a busy lease blocks replacement until release succeeds', () async {
      await repo.bindRuntime(runtime);
      when(() => runtime.disposeAgent(agent)).thenAnswer(
        (_) async => const DisposeAgentRejected(
          reason: AgentRuntimeRejectionReason.busy,
        ),
      );
      expect(await repo.bindRuntime(null), isA<RuntimeBindingFailed>());
      when(
        () => runtime.disposeAgent(agent),
      ).thenAnswer((_) async => const DisposeAgentDisposed());
      expect(await repo.bindRuntime(runtime), isA<RuntimeBound>());
    });

    test('is idempotent', () async {
      await repo.bindRuntime(runtime, contextSize: 2048);
      await repo.dispose();
      await repo.dispose();
    });
  });
}
