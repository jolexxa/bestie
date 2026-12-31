import 'package:agent_repository/agent_repository.dart';
import 'package:agents_use_case/agents_use_case.dart';
import 'package:best_text/best_text.dart';
import 'package:bestie_chat_view/src/state/chat_input.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/view/components/chat_input_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:pl_detection/pl_detection.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sandbox_repository/sandbox_repository.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

class _MockAgentsUseCase extends Mock implements AgentsUseCase {
  _MockAgentsUseCase() {
    when(() => capabilitiesOf(any())).thenReturn(SessionCapabilities.observer);
    when(
      () => capabilitiesOf(primaryAgentSessionId),
    ).thenReturn(SessionCapabilities.primary);
    when(() => voiceChanges).thenAnswer((_) => const Stream.empty());
  }
}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSandboxUseCase extends Mock implements SandboxUseCase {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

const _size = Size(60, 8);

/// Run-in at the pane's edge: `YOU`, then the field.
const _runIn = ChatColumn(contentLeft: 0, measure: 60, hanging: false);

/// Where the field's first character sits, past `YOU` and its gap.
const _fieldX = 5;

ChatInputFit _fit(ChatColumn column, {int rows = 6}) =>
    ChatInputFit.of(column: column, rightEdge: _size.width.toInt(), rows: rows);

ChatLogic _logic({FollowUpQueueState followUps = FollowUpQueueState.empty}) {
  final useCase = _MockAgentsUseCase();
  when(() => useCase.followUpsStateOf(any())).thenReturn(followUps);
  when(
    () => useCase.followUpsOf(any()),
  ).thenAnswer((_) => const Stream.empty());
  final provider = _MockProviderUseCase();
  final tools = _MockToolsUseCase();
  final sandbox = _MockSandboxUseCase();
  when(
    () => sandbox.readiness,
  ).thenAnswer((_) => _seeded(const SandboxReady()));
  when(
    () => sandbox.pendingApproval,
  ).thenAnswer((_) => _seeded<ApprovalRequest?>(null));
  const idle = ConversationIdle(
    timeline: ConversationTimeline.empty,
    conversationPhase: ConversationPhase.idle,
  );
  when(() => useCase.conversationState).thenReturn(idle);
  when(() => useCase.conversationStateOf(any())).thenReturn(idle);
  when(() => useCase.viewedSessionId).thenReturn(primaryAgentSessionId);
  when(
    () => useCase.viewedSessionStream,
  ).thenAnswer((_) => _seeded(primaryAgentSessionId));
  when(
    () => useCase.conversationStreamOf(any()),
  ).thenAnswer((_) => const Stream.empty());
  when(() => provider.status).thenReturn(const ProviderStatusUnconfigured());
  when(() => provider.statusStream).thenAnswer((_) => const Stream.empty());
  when(
    () => useCase.conversationStream,
  ).thenAnswer((_) => const Stream.empty());
  when(
    () => useCase.subagentSummariesStream,
  ).thenAnswer((_) => const Stream.empty());
  when(
    () => useCase.conversationReplacements,
  ).thenAnswer((_) => const Stream.empty());
  when(() => useCase.rewindRequests).thenAnswer((_) => const Stream.empty());
  when(() => useCase.reasoningMode).thenAnswer((_) => _seeded('auto'));
  when(() => useCase.debugView).thenAnswer((_) => _seeded(false));
  when(
    () => tools.backgroundJobs,
  ).thenAnswer(
    (_) => _seeded(const <AgentSessionId, List<JobRunningInBackground>>{}),
  );
  return ChatLogic(
    useCase: useCase,
    providerUseCase: provider,
    toolsUseCase: tools,
    sandboxUseCase: sandbox,
  );
}

BehaviorSubject<T> _seeded<T>(T value) {
  final subject = BehaviorSubject<T>.seeded(value);
  addTearDown(subject.close);
  return subject;
}

Future<void> _drag(NoctermTester tester, int fromX, int toX) async {
  await tester.sendMouseEvent(
    MouseEvent(button: MouseButton.left, x: fromX, y: 0, pressed: true),
  );
  await tester.sendMouseEvent(
    MouseEvent(
      button: MouseButton.left,
      x: toX,
      y: 0,
      pressed: true,
      isMotion: true,
      buttons: const {MouseButton.left},
    ),
  );
  await tester.sendMouseEvent(
    MouseEvent(button: MouseButton.left, x: toX, y: 0, pressed: false),
  );
  await tester.pump();
}

final LanguageRegistry _languages = allLanguagesRegistry();
final Detector _detector = Detector(detectableLanguages);

void main() {
  late ChatLogic logic;
  late EditorController textController;
  late _MockOSPlatformRepository platform;
  late int quits;
  late int recalls;
  late int zoneEntries;
  late int submits;

  setUp(() {
    logic = _logic()..start();
    textController = EditorController(text: 'Hello World');
    platform = _MockOSPlatformRepository();
    when(() => platform.copyToClipboard(any())).thenAnswer((_) async {});
    quits = 0;
    recalls = 0;
    zoneEntries = 0;
    submits = 0;
  });

  tearDown(() {
    textController.dispose();
    logic
      ..stop()
      ..dispose();
  });

  Future<void> pumpRow(
    NoctermTester tester, {
    ChatColumn column = _runIn,
    ChatInputFit? fit,
    int rows = 6,
    SelectionKeyHandler? zoneKeys,
  }) => tester.pumpComponent(
    RepositoryProvider<OSPlatformRepository>.value(
      value: platform,
      child: Provider<RouterContext>(
        value: RouterContext(
          mode: AppMode.chat,
          overlayOpen: false,
          switchToMode: (_) {},
          toggleConfig: () {},
        ),
        child: InputActions(
          actions: [
            KeyAction(
              label: 'Quit',
              key: LogicalKey.keyC,
              ctrl: true,
              onActivate: () => quits++,
            ),
          ],
          child: AppTheme(
            data: appThemeDefault,
            child: TuiTheme(
              data: appThemeDefault.tui,
              child: SelectionInputHost(
                child: SelectableHandler(
                  selected: zoneKeys != null,
                  onKey: zoneKeys ?? (_) => false,
                  child: ChatInputRow(
                    textController: textController,
                    state: logic.value,
                    column: column,
                    fit: fit ?? _fit(column, rows: rows),
                    scrollController: ScrollController(),
                    languages: _languages,
                    detector: _detector,
                    onSubmitted: () => submits++,
                    onEnterZone: () => zoneEntries++,
                    onRecallDraft: () => recalls++,
                    focused: true,
                    rows: rows,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  test('a mouse drag copies the selection and then unselects', () async {
    await testNocterm('composer drag', size: _size, (tester) async {
      await pumpRow(tester);

      await _drag(tester, _fieldX + 1, _fieldX + 4);

      verify(() => platform.copyToClipboard('ell')).called(1);
      expect(
        textController.selection,
        Selection.cursor(4),
      );
    });
  });

  test('a paste lands whole, past the visible rows', () async {
    await testNocterm('composer paste', size: _size, (tester) async {
      textController.text = '';
      await pumpRow(tester);
      final lines = List.generate(8, (index) => 'line ${index + 1}');

      await tester.paste(lines.join('\r\n'));

      expect(textController.text.split('\n'), lines);
      verifyNever(() => platform.copyToClipboard(any()));
    });
  });

  test('a one-row composer still wraps, scrolls and keeps newlines', () async {
    await testNocterm('composer one row', size: _size, (tester) async {
      textController.text = '';
      await pumpRow(tester, rows: 1);
      await tester.paste('first\r\nsecond');
      expect(textController.text, 'first\nsecond');
      expect(tester.terminalState, containsText('second'));
      expect(tester.terminalState, isNot(containsText('first')));

      await tester.sendMouseEvent(
        const MouseEvent(
          button: MouseButton.wheelUp,
          x: 10,
          y: 0,
          pressed: true,
        ),
      );
      expect(tester.terminalState, containsText('first'));
      expect(tester.terminalState, isNot(containsText('second')));
    });
  });

  test('Ctrl+C quits even with a selection', () async {
    await testNocterm('composer ctrl+c', size: _size, (tester) async {
      await pumpRow(tester);
      await tester.sendKeyEvent(
        const KeyboardEvent(
          logicalKey: LogicalKey.keyA,
          modifiers: ModifierKeys(ctrl: true),
        ),
      );
      expect(textController.selection.isCollapsed, isFalse);

      await tester.sendKeyEvent(
        const KeyboardEvent(
          logicalKey: LogicalKey.keyC,
          modifiers: ModifierKeys(ctrl: true),
        ),
      );

      expect(quits, 1);
      verifyNever(() => platform.copyToClipboard(any()));
    });
  });

  test('Enter in the field sends what it holds', () async {
    await testNocterm('composer submit', size: _size, (tester) async {
      await pumpRow(tester);

      await tester.sendKeyEvent(
        const KeyboardEvent(logicalKey: LogicalKey.enter),
      );

      expect(submits, 1);
    });
  });

  group('recalling the draft', () {
    const queued = FollowUpQueueState(
      waiting: [],
      drafts: [UserDraft('later')],
    );

    Future<void> up(NoctermTester tester) => tester.sendKeyEvent(
      const KeyboardEvent(logicalKey: LogicalKey.arrowUp),
    );

    test('↑ on an empty field pulls a queued draft back', () async {
      logic
        ..stop()
        ..dispose();
      logic = _logic(followUps: queued)..start();
      await testNocterm('recall draft', size: _size, (tester) async {
        textController.text = '';
        await pumpRow(tester);

        await up(tester);

        expect(recalls, 1);
      });
    });

    test('↑ with text in the field moves the cursor instead', () async {
      logic
        ..stop()
        ..dispose();
      logic = _logic(followUps: queued)..start();
      await testNocterm('recall draft typed', size: _size, (tester) async {
        await pumpRow(tester);

        await up(tester);

        expect(recalls, 0);
      });
    });

    test('↑ without a draft does nothing', () async {
      await testNocterm('recall no draft', size: _size, (tester) async {
        textController.text = '';
        await pumpRow(tester);

        await up(tester);

        expect(recalls, 0);
      });
    });
  });

  group('entering the zone', () {
    const roster = [
      WorkerSummary(
        id: 'sub-1',
        name: AgentName('RSRCH'),
        status: WorkerStatus.running,
      ),
    ];

    Future<void> down(NoctermTester tester) => tester.sendKeyEvent(
      const KeyboardEvent(logicalKey: LogicalKey.arrowDown),
    );

    test('↓ at the end of the text hands focus to the zone', () async {
      logic.input(const SubagentsChanged(roster));
      await testNocterm('enter zone', size: _size, (tester) async {
        textController.selection = Selection.cursor(textController.text.length);
        await pumpRow(tester);

        await down(tester);

        expect(zoneEntries, 1);
      });
    });

    test('↓ inside the text moves the cursor instead', () async {
      logic.input(const SubagentsChanged(roster));
      await testNocterm('enter zone mid-text', size: _size, (tester) async {
        textController.selection = Selection.cursor(2);
        await pumpRow(tester);

        await down(tester);

        expect(zoneEntries, 0);
      });
    });

    test('↓ with the zone already focused leaves it be', () async {
      logic
        ..input(const SubagentsChanged(roster))
        ..input(const EnterAgentsZone());
      await testNocterm('enter zone focused', size: _size, (tester) async {
        textController.selection = Selection.cursor(textController.text.length);
        await pumpRow(tester);

        await down(tester);

        expect(zoneEntries, 0);
      });
    });

    test('a focused zone takes ↑ before a queued draft can', () async {
      logic
        ..stop()
        ..dispose();
      logic = _logic(
        followUps: const FollowUpQueueState(
          waiting: [],
          drafts: [UserDraft('later')],
        ),
      )..start();
      final zoneKeys = <KeyboardEvent>[];
      await testNocterm('zone before recall', size: _size, (tester) async {
        textController.text = '';
        await pumpRow(
          tester,
          zoneKeys: (event) {
            zoneKeys.add(event);
            return true;
          },
        );

        await tester.sendKeyEvent(
          const KeyboardEvent(logicalKey: LogicalKey.arrowUp),
        );

        expect(zoneKeys, hasLength(1));
        expect(recalls, 0);
      });
    });

    test('↓ without subagents does nothing', () async {
      await testNocterm('enter zone none', size: _size, (tester) async {
        textController.selection = Selection.cursor(textController.text.length);
        await pumpRow(tester);

        await down(tester);

        expect(zoneEntries, 0);
      });
    });
  });

  group('placement', () {
    List<String> drawn(NoctermTester tester) => screenText(tester).split('\n');

    test('runs YOU in at the content edge, the field after it', () async {
      await testNocterm('input run-in', size: _size, (tester) async {
        textController.text = '';
        await pumpRow(
          tester,
          column: const ChatColumn(contentLeft: 4, measure: 50, hanging: false),
        );

        final row = drawn(tester).first;
        expect(row.indexOf(ChatInputRow.label), 4);
        expect(row.indexOf('Message'), 4 + 3 + labelGap);
      });
    });

    test('hangs YOU in the margin, the field on the content column', () async {
      const column = ChatColumn(contentLeft: 20, measure: 30, hanging: true);
      await testNocterm('input hanging', size: _size, (tester) async {
        textController.text = '';
        await pumpRow(tester, column: column);

        final row = drawn(tester).first;
        expect(row.indexOf(ChatInputRow.label) + 3, column.labelRight);
        expect(row.indexOf('Message'), column.contentLeft);
      });
    });

    test('puts YOU on a row of its own when it goes above', () async {
      const column = ChatColumn(contentLeft: 2, measure: 22, hanging: false);
      await testNocterm('input label above', size: _size, (tester) async {
        textController.text = '';
        final fit = ChatInputFit.of(column: column, rightEdge: 24, rows: 3);
        expect(fit.labelAbove, isTrue);
        await pumpRow(tester, column: column, fit: fit, rows: 3);

        final rows = drawn(tester);
        expect(rows[0].trim(), ChatInputRow.label);
        expect(rows[1].indexOf('Message'), column.contentLeft);
      });
    });

    test('says the same thing in faint italics whatever is going on', () async {
      await testNocterm('input placeholder', size: _size, (tester) async {
        textController.text = '';
        await pumpRow(tester);

        expect(drawn(tester).first, contains(ChatInputRow.placeholder));
        final style = tester.terminalState
            .getCellAt(drawn(tester).first.indexOf('bestie'), 0)!
            .style;
        expect(style.color, appThemeDefault.textFaint);
        expect(style.fontStyle, FontStyle.italic);
        final label = tester.terminalState.getCellAt(0, 0)!.style;
        expect(label.color, appThemeDefault.textFaint);
        expect(label.fontWeight, FontWeight.bold);
      });
    });
  });
}
