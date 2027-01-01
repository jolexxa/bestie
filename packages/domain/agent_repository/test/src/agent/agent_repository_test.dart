import 'dart:async';
import 'dart:typed_data';

import 'package:agent_repository/agent_repository.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:agentic_session/agentic_session.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:conversation_store/conversation_store.dart'
    hide ConversationBusy;
import 'package:conversation_store/conversation_store.dart'
    as storage
    show ConversationBusy;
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
  late MockConversationImages images;
  late MockConversationCatalog catalog;
  late AgentRepository repo;

  AgentRepository buildRepository({SessionRestored? history}) =>
      AgentRepository(
        session: openTestSession(store, initial: history),
        images: images,
        catalog: catalog,
        workingDirectory: '/work',
        configuration: testAgentConfiguration,
        toolDefinitions: toolDefinitions,
        subagentToolDefinitions: toolDefinitions,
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
    images = MockConversationImages();
    catalog = MockConversationCatalog();

    repo = buildRepository();
  });

  tearDown(() async {
    await repo.dispose();
    if (!events.isClosed) await events.close();
    if (!pool.isClosed) await pool.close();
  });

  test('load failures are distinct from busy or superseded requests', () {
    const results = <LoadConversationResult>[
      ConversationLoaded(),
      ConversationBusy(),
      ConversationSuperseded(),
      InvalidConversationId(),
      ConversationUnreadable(),
      ConversationNotFound(),
    ];
    expect(results.whereType<ConversationLoadFailure>(), [
      isA<InvalidConversationId>(),
      isA<ConversationUnreadable>(),
      isA<ConversationNotFound>(),
    ]);
  });

  test(
    'a prompt reservation owns only its turn and leaves new drafts editable',
    () async {
      await repo.bindRuntime(runtime);
      const options = TurnOptions.baseline('test');
      final output = repo.sequencedEvents.first;
      final prompt = repo.prompt('first', options) as PromptReserved;
      expect(await prompt.accepted, isTrue);
      expect(await repo.submit('next', options), isTrue);
      expect(repo.takeDraft(primaryAgentSessionId), 'next');
      expect(repo.takeDraft(primaryAgentSessionId), isNull);
      repo.cancelPrompt(prompt.sequence);
      final terminal = await output;
      expect(terminal.sequence, prompt.sequence);
      expect(terminal.event, isA<TurnStopped>());
      expect(repo.outputs.lookup(primaryAgentSessionId, 'missing'), isNull);
      expect(repo.outputs.newest, isEmpty);
    },
  );

  test(
    'unconfirmed writes block close and keep the same response for retry',
    () async {
      await repo.bindRuntime(runtime);
      await repo.submit('first', const TurnOptions.baseline('test'));
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const RolledBack('disk full'));
      events.add(
        AgentCompleted(
          agent: agentHandle,
          timestamp: DateTime.utc(2026),
          transcript: ts([
            ...repo.primary.transcript.transcript.entries,
            asstTE('saved answer'),
          ]),
        ),
      );
      await pump();
      expect(repo.needsSave.value, isTrue);
      expect(await repo.dispose(), isA<RuntimeBindingFailed>());
      verifyNever(() => runtime.disposeAgent(agent));
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await repo.retrySave(), isTrue);
      await pump();
      expect(repo.needsSave.value, isFalse);
      expect(rowsOf(repo.primary.timeline.items).map((row) => row.text), [
        'first',
        'saved answer',
      ]);
      expect(await repo.dispose(), isA<RuntimeDetached>());
      verify(() => runtime.disposeAgent(agent)).called(1);
    },
  );

  test(
    'failed cancellation writes report a blocked close before retry',
    () async {
      await repo.bindRuntime(runtime);
      await repo.submit('first', const TurnOptions.baseline('test'));
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const RolledBack('disk full'));
      final closing = repo.dispose();
      expect(repo.dispose(), same(closing));
      expect(await closing, isA<RuntimeBindingFailed>());
      expect(repo.needsSave.value, isTrue);
      verifyNever(() => runtime.disposeAgent(agent));
      final release = Completer<DisposeAgentResult>();
      when(() => runtime.disposeAgent(agent)).thenAnswer((_) => release.future);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      final retry = repo.dispose();
      await pump();
      expect(repo.needsSave.value, isFalse);
      expect(repo.dispose(), same(retry));
      release.complete(const DisposeAgentDisposed());
      expect(await retry, isA<RuntimeDetached>());
      verify(agent.cancel).called(1);
      verify(() => runtime.disposeAgent(agent)).called(1);
    },
  );

  test('clears other sessions while retaining the current open', () async {
    final id = repo.primary.transcript.conversationId;
    when(
      () => catalog.clearAll(activeId: id),
    ).thenAnswer((_) async => ConversationClearance({'elsewhere'}, {}, null));
    expect(await repo.clearOtherConversations(), isA<ConversationsCleared>());
    expect(repo.primary.transcript.conversationId, id);
    when(() => catalog.clearAll(activeId: id)).thenAnswer(
      (_) async => ConversationClearance({}, {
        'busy': const storage.ConversationBusy(),
      }, null),
    );
    expect(
      await repo.clearOtherConversations(),
      isA<ClearConversationsFailed>(),
    );
  });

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
    await pump();
    const imageCall = ToolCallDefault(
      id: 'call',
      name: 'view_image',
      arguments: {},
    );
    final entry = toolCallTE(imageCall.id, name: imageCall.name);
    events
      ..add(
        AgentToolCallEmitted(
          timestamp: DateTime.utc(2026),
          agent: agentHandle,
          entryId: entry.id,
          blockId: TranscriptBlockId.v7(),
          toolCall: imageCall,
        ),
      )
      ..add(
        AgentToolsRequested(
          timestamp: DateTime.utc(2026),
          agent: agentHandle,
          entry: entry,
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
    when(() => images.saveImage(id, image)).thenAnswer((_) => pending.future);
    final accepting = repo.acceptImage(request, image);
    await pump();
    verify(() => images.saveImage(id, image)).called(1);
    repo.primary.cancel();
    pending.complete(
      const ImageSaved(
        ImageRef(digest: 'digest', mediaType: 'image/jpeg', byteCount: 3),
      ),
    );
    expect(await accepting, isA<ImageRequestExpired>());
    expect(await repo.acceptImage(request, image), isA<ImageRequestExpired>());
    verifyNever(() => images.saveImage(id, image));
  });

  test(
    'a new open reacquires current context and ignores old replies',
    () async {
      await repo.bindRuntime(runtime);
      repo.updateContext(const ModelContextUpdate('sandbox', 1, 'preparing'));

      Future<SubmissionContext> submit() async {
        repo.primary.submit('go');
        await pump();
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

      final old = await submit();
      final prior = old.pending(const []);
      expect(old.launch(prior), isTrue);
      expect(await old.accept(prior), isTrue);
      repo.updateContext(const ModelContextUpdate('sandbox', 2, 'ready'));
      final replacement = old.pending([prior.single.id]);
      await repo.dispose();
      repo = buildRepository(
        history: restoredSession(entries: [msgUser('old')]),
      )..updateContext(const ModelContextUpdate('sandbox', 2, 'ready'));
      await repo.bindRuntime(runtime);
      final active = await submit();
      expect(old.launch(replacement), isFalse);
      expect(await old.accept(replacement), isFalse);
      expect(old.pending(const []), isEmpty);
      final current = active.pending(const []).single;
      expect(current.id, isNot(replacement.single.id));
      expect(
        (current.blocks.single as TranscriptParagraphBlock).text,
        contains('ready'),
      );
    },
  );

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

    test('an absent agent produces a scoped unavailable observation', () async {
      final source = repo.observe('absent');
      expect(source.value.openId, repo.openId);
      expect(source.value.agentId, 'absent');
      expect(await source.single, isA<AgentUnavailable>());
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
      final saved = restoredSession(
        entries: [msgUser('hi')],
        id: 'c-9',
      ).summary;
      final shadow = restoredSession(
        entries: [msgUser('out of date')],
        id: repo.conversationId,
      ).summary;
      when(
        catalog.list,
      ).thenAnswer((_) async => ConversationListing([saved, shadow], {}, null));
      final listed = await repo.conversations();
      expect(listed.map((row) => row.id), [repo.conversationId, 'c-9']);
      expect(listed.first.firstUserMessage, isEmpty);
      expect(listed.last.firstUserMessage, 'hi');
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

    test('lists the primary calls of one tool, newest first', () async {
      await repo.dispose();
      repo = buildRepository(
        history: restoredSession(
          entries: [
            toolCall('call-1'),
            toolCall('call-2', name: 'web'),
            toolCall('call-3'),
          ],
        ),
      );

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
        final saved = restoredSession(
          entries: [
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
          ],
        );
        final restored = buildRepository(
          history: saved,
        );
        addTearDown(restored.dispose);
        final window = restored.primary.transcript.transcript.activeWindow;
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
        expect(
          window.first.id.value.uuid,
          saved.entries.values.whereType<CompactionEntry>().single.id,
        );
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
        await repo.dispose();
        repo = buildRepository(
          history: restoredSession(
            entries: [
              toolCall('call-1', name: 'web_fetch'),
              toolResponse('call-1', contribution: stored),
              toolCall('call-2', name: 'web_fetch'),
              toolResponse(
                'call-2',
                contribution: const ExitContribution(status: ExitedWithCode(0)),
              ),
              toolCall('call-3', name: 'web_fetch'),
              toolResponse('call-3', contribution: stored),
            ],
          ),
        );

        expect(repo.primary.transcript.recordedCallIds(), ['call-3', 'call-1']);
      },
    );

    test('lists no recorded calls when no response left a record', () async {
      await repo.dispose();
      repo = buildRepository(
        history: restoredSession(
          entries: [toolCall('call-1'), toolResponse('call-1')],
        ),
      );

      expect(repo.primary.transcript.recordedCallIds(), isEmpty);
    });
  });

  group('rewindTo', () {
    late MessageEntry first;
    late MessageEntry second;
    late RewindTarget target;
    setUp(() async {
      await repo.dispose();
      first = msgUser('first');
      second = msgUser('second', responseId: 2);
      repo = buildRepository(
        history: restoredSession(
          entries: [
            first,
            msgAsst('reply'),
            second,
            msgAsst('more', responseId: 2),
          ],
        ),
      );
      target = repo.rewindTargets.singleWhere(
        (item) => item.entryId == second.id,
      );
      clearInteractions(store);
    });

    test('a running primary cannot be rewound', () async {
      await repo.bindRuntime(runtime);
      repo.primary.submit('one more thing');
      await pump();
      final before = repo.primary.transcript.entries;
      expect(await repo.rewindTo(target), isA<RewindUnavailable>());
      expect(repo.primary.transcript.entries, before);
    });

    test('displays the new selection only after its draft commits', () async {
      final writing = Completer<CommitResult>();
      when(() => store.commit(any())).thenAnswer((_) => writing.future);
      final changing = repo.rewindTo(target);
      await pump();
      expect(repo.draft, isNull);
      expect(repo.primary.transcript.entries, hasLength(4));
      writing.complete(const Committed());
      expect(await changing, isA<Rewound>());
      expect(repo.draft!.text, 'second');
      expect(repo.primary.transcript.entries, hasLength(2));
      final saved =
          verify(() => store.commit(captureAny())).captured.single
              as SessionChange;
      expect(saved.session.id, repo.conversationId);
      expect(saved.draft!.original.id, target.admissionId);
      expect(saved.entries, isEmpty);
      expect(
        await repo.rewindTo(repo.rewindTargets.single),
        isA<RewindUnavailable>(),
      );
      expect(await repo.discardDraft('other draft'), isFalse);
      expect(await repo.discardDraft(repo.draft!.id), isTrue);
      expect(repo.draft, isNull);
    });

    test(
      'an empty rewind preserves the saved id and offers a root draft',
      () async {
        final id = repo.conversationId;
        final draft = repo.drafts.firstWhere((item) => item != null);
        final root = repo.rewindTargets.singleWhere(
          (item) => item.entryId == first.id,
        );
        expect(await repo.rewindTo(root), isA<Rewound>());
        expect((await draft)!.text, 'first');
        expect(repo.primary.transcript.isEmpty, isTrue);
        expect(repo.conversationId, id);
        when(
          catalog.list,
        ).thenAnswer((_) async => ConversationListing([], {}, null));
        final listed = (await repo.conversations()).single;
        expect(listed.firstUserMessage, 'Draft');
        expect(listed.searchText, isEmpty);
      },
    );

    test(
      'rollback preserves the previous selected transcript and target',
      () async {
        final before = repo.primary.transcript.entries;
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const RolledBack('disk full'));
        expect(await repo.rewindTo(target), isA<RewindSaveFailed>());
        expect(repo.draft, isNull);
        expect(repo.primary.transcript.entries, before);
        when(
          () => store.commit(any()),
        ).thenAnswer((_) async => const Committed());
        expect(await repo.rewindTo(target), isA<Rewound>());
      },
    );

    test(
      'a stale open cannot target a subsequent incarnation of the same save',
      () async {
        final old = repo.openId;
        await repo.dispose();
        repo = buildRepository(
          history: restoredSession(entries: [first, second]),
        );
        expect(repo.openId, isNot(old));
        expect(await repo.rewindTo(target), isA<RewindUnavailable>());
        expect(repo.primary.transcript.entries, hasLength(2));
        verifyNever(() => store.commit(any()));
      },
    );

    test('only admitted user rows expose targets', () {
      expect(
        repo.rewindTargets.map((item) => item.entryId),
        unorderedEquals([first.id, second.id]),
      );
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

  Future<ToolCallIdentity> handoff() async {
    await repo.dispose();
    toolDefinitions = offering(const [bashDefinition]);
    repo = buildRepository();
    await repo.bindRuntime(runtime, contextSize: 2048);
    repo.primary.submit('run');
    await pump();
    final identity = await backgroundCall(
      repo,
      events,
      agent: agentHandle,
      call: const ToolCallDefault(
        id: 'call-1',
        name: 'bash',
        arguments: {'command': 'sleep 30'},
      ),
    );
    events.add(
      AgentCompleted(
        timestamp: DateTime.utc(2026),
        agent: agentHandle,
        transcript: emptyTranscript(),
      ),
    );
    await pump();
    return identity;
  }

  for (final consumed in [false, true]) {
    test('recover a verified job once, consumed=$consumed', () async {
      await repo.dispose();
      final report = jobReport('job');
      final saved = restoredSession(
        id: report.identity.conversationId,
        handoffs: ['job'],
      );
      final handoff = saved.revision.operations
          .whereType<CallEvidence>()
          .single;
      final history = openTestSession(store, initial: saved);
      final unknown = DeliveredJobReport(
        identity: report.identity,
        toolName: 'bash',
        succeeded: false,
        unknown: true,
        body: 'Interrupted',
      );
      expect(await history.saveReport(unknown), isA<Committed>());
      if (consumed) {
        final admitted = await history.beginTurn(
          agentId: primaryAgentSessionId,
        );
        final turn = (admitted as TurnAdmitted).turn;
        expect(await turn.finish(HistoryOutcome.completed), isA<Committed>());
      }
      final snapshot = history.selected.value;
      await history.close();
      repo = buildRepository(history: snapshot);
      clearInteractions(store);
      expect(repo.settledReport(report.identity), unknown);
      expect(await repo.deliverReport(report), isA<JobDisplaced>());
      expect(
        await repo.recoverReport(report, handoffId: 'wrong'),
        isA<JobDisplaced>(),
      );
      expect(
        await repo.recoverReport(
          JobReport(
            identity: report.identity,
            toolName: 'bash',
            arguments: const {},
            outcome: const JobReleaseUnknown('Still lost'),
          ),
          handoffId: handoff.id,
        ),
        isA<JobDisplaced>(),
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        expect(
          await repo.recoverReport(report, handoffId: handoff.id),
          isA<JobRecorded>(),
        );
      }
      verify(() => store.commit(any())).called(1);
      expect(repo.settledReport(report.identity)!.succeeded, isTrue);
      final waiting = repo.primary.followUps.state.waiting;
      final entries = repo.primary.transcript.entries
          .whereType<JobReportEntry>();
      if (consumed) {
        expect(waiting, isEmpty);
        expect(entries.single.reports.single, unknown);
      } else {
        expect(entries, isEmpty);
        expect((waiting.single as JobReportFollowUp).report.succeeded, isTrue);
      }
    });
  }

  test('delivers a settled report to the live primary', () async {
    final identity = await handoff();
    clearInteractions(agent);
    final outcome = await repo.deliverReport(
      JobReport(
        identity: identity,
        toolName: 'bash',
        arguments: const {},
        outcome: const JobSucceeded('done'),
      ),
    );
    expect(outcome, isA<JobRecorded>());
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

  test(
    'freeze drains an outstanding receipt without waking the agent',
    () async {
      final identity = await handoff();
      clearInteractions(agent);
      repo
        ..freeze()
        ..freeze();
      repo.primary.holdUpdates(hold: false);
      expect(repo.primary.submit('late'), isFalse);
      expect(
        await repo.submit('late', const TurnOptions.baseline('test')),
        isFalse,
      );
      const failure = RolledBack('full');
      when(() => store.commit(any())).thenAnswer((_) async => failure);
      final report = JobReport(
        identity: identity,
        toolName: 'bash',
        arguments: const {},
        outcome: const JobSucceeded('done'),
      );
      final first = repo.deliverReport(report);
      expect(repo.deliverReport(report), same(first));
      await repo.needsSave.firstWhere((blocked) => blocked);
      expect(repo.primary.followUps.state.waiting, isEmpty);
      when(
        () => store.commit(any()),
      ).thenAnswer((_) async => const Committed());
      expect(await repo.retrySave(), isTrue);
      expect(await first, isA<JobRecorded>());
      await pump();
      expect(repo.primary.followUps.state.waiting, hasLength(1));
      verifyNever(
        () => agent.run(
          any(),
          config: any(named: 'config'),
          snapshots: any(named: 'snapshots'),
          context: any(named: 'context'),
          goal: any(named: 'goal'),
        ),
      );
    },
  );

  test('exposes the configuration it was last handed', () {
    const revised = AgentConfiguration(
      compactionRatio: 0.5,
      maxToolCallCharacters: 123,
    );

    repo.configuration = revised;

    expect(repo.configuration, revised);
  });

  test('ignores reports and stop requests for unknown subagents', () async {
    final result = await repo.deliverReport(
      const JobReport(
        identity: ToolCallIdentity(
          conversationId: 'conversation',
          agentId: 'missing',
          responseId: 'attempt',
          callId: 'call',
        ),
        toolName: 'subagent',
        arguments: {},
        outcome: JobSucceeded('done'),
      ),
    );
    expect(result, isA<JobDisplaced>());
    await repo.endSubagent('missing');

    expect(repo.subagents, isEmpty);
  });

  group('noteRunningInBackground', () {
    JobRunningInBackground job({String agentId = primaryAgentSessionId}) =>
        JobRunningInBackground(
          identity: ToolCallIdentity(
            conversationId: repo.primary.transcript.conversationId,
            agentId: agentId,
            responseId: 'attempt',
            callId: 'call-1',
          ),
          toolName: 'bash',
          labelTemplate: r'Running ${command}',
          labelArguments: const {'command': 'sleep 30'},
        );

    BackgroundJobTimelineItem? rowOn(AgentSession session) => session
        .timeline
        .items
        .whereType<BackgroundJobTimelineItem>()
        .singleOrNull;

    test('gives the agent a row for the job, as it was labeled', () async {
      await handoff();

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

    test('keeps the row out of what the model reads', () async {
      // The model was already told in the call's own response.
      await handoff();

      // Persisted, so the row survives a reload — but absent from the prompt.
      expect(
        repo.primary.transcript.entries
            .whereType<JobRunningInBackgroundEntry>(),
        hasLength(1),
      );
      expect(repo.primary.transcript.transcript.entries, hasLength(3));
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

    final stats = await repo.contextStats(primaryAgentSessionId).first;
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
      await pump();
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

      final texts = committedEntries(store).whereType<MessageEntry>().map(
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
