import 'dart:async';
import 'dart:convert';

import 'package:bestie_chat_view/src/view/components/message_details_pane.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart'
    show DetailsTab, DetailsView;
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:platform_repository/platform_repository.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:shell_use_case/shell_use_case.dart';
import 'package:terminal_screen/terminal_screen.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:tools_use_case/tools_use_case.dart';

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSurface extends Mock implements TerminalSurface {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

/// A shell feature holding nothing and remembering nothing: no live shell,
/// and no record left behind either, which is what every tool call here is.
ShellUseCase _noShells() {
  final shell = _MockShellUseCase();
  when(
    () => shell.watchShell(any(), agentId: any(named: 'agentId')),
  ).thenAnswer((_) => Stream.value(const ShellCallNone()));
  return shell;
}

/// A tools feature that left no text record for any call.
ToolsUseCase _noRecords() => _records(const ToolRecordNone());

/// A tools feature answering every record watch with [attachment].
ToolsUseCase _records(ToolRecordAttachment attachment) {
  final tools = _MockToolsUseCase();
  when(
    () => tools.watchRecord(any(), agentId: any(named: 'agentId')),
  ).thenAnswer((_) => Stream.value(attachment));
  return tools;
}

Component _themed(
  Component child, {
  ShellUseCase? shell,
  ToolsUseCase? tools,
}) => RepositoryProvider<ShellUseCase>.value(
  value: shell ?? _noShells(),
  child: RepositoryProvider<ToolsUseCase>.value(
    value: tools ?? _noRecords(),
    child: AppTheme(
      data: appThemeDefault,
      child: TuiTheme(
        data: appThemeDefault.tui,
        child: SizeClassProvider(child: child),
      ),
    ),
  ),
);

/// Presses, moves, and releases the left button, which is what a user
/// selecting a run of text does.
Future<void> _drag(
  NoctermTester tester, {
  required (int, int) from,
  required (int, int) to,
}) async {
  await tester.sendMouseEvent(
    MouseEvent(
      button: MouseButton.left,
      x: from.$1,
      y: from.$2,
      pressed: true,
    ),
  );
  await tester.sendMouseEvent(
    MouseEvent(
      button: MouseButton.left,
      x: to.$1,
      y: to.$2,
      pressed: true,
      isMotion: true,
      buttons: const {MouseButton.left},
    ),
  );
  await tester.sendMouseEvent(
    MouseEvent(button: MouseButton.left, x: to.$1, y: to.$2, pressed: false),
  );
}

class _Selection extends ChangeNotifier
    implements ValueListenable<TimelineItem> {
  _Selection(this._value);

  TimelineItem _value;

  @override
  TimelineItem get value => _value;

  set value(TimelineItem item) {
    _value = item;
    notifyListeners();
  }
}

Component _paneOver(_Selection selection, {ShellUseCase? shell}) => _themed(
  ValueListenableBuilder<TimelineItem>(
    valueListenable: selection,
    builder: (context, item, _) =>
        MessageDetailsPane(agentId: 'primary', selected: item),
  ),
  shell: shell,
);

final _t0 = DateTime.utc(2026);

TranscriptParagraphBlock _lines(int count) => _block(
  text: [for (var i = 1; i <= count; i++) 'line $i'].join('\n\n'),
  startedAfter: Duration.zero,
  endedAfter: const Duration(milliseconds: 800),
  tokens: 20,
);

ReasoningStubTimelineItem _thinking(int lines) => ReasoningStubTimelineItem(
  id: 'r1',
  timestamp: _t0,
  text: [for (var i = 1; i <= lines; i++) 'line $i'].join('\n\n'),
  running: true,
);

ReasoningStubTimelineItem _reasoning() => ReasoningStubTimelineItem(
  id: 'r1',
  timestamp: _t0,
  text: 'thinking hard',
  stat: BlockStat(
    startedAt: _t0,
    endedAt: _t0.add(const Duration(milliseconds: 1200)),
    tokenCount: 51,
  ),
);

ToolActivityTimelineItem _tool({
  String name = 'calculator',
  bool isError = false,
  String output = '4',
  Contribution? contribution,
  Map<String, Object?> arguments = const {'expression': '2+2'},
}) => ToolActivityTimelineItem(
  id: 't1',
  timestamp: _t0,
  stat: BlockStat(startedAt: _t0, endedAt: _t0),
  toolCall: ToolCallDefault(id: 'tc1', name: name, arguments: arguments),
  labelTemplate: r'Calculated ${expression}',
  result: isError
      ? const ToolCallFailed(
          callId: 'tc1',
          toolName: 'calculator',
          message: 'boom',
          elapsedMs: 35,
        )
      : ToolCallSucceeded(
          callId: 'tc1',
          toolName: 'calculator',
          content: output,
          elapsedMs: 35,
          contribution: contribution,
        ),
);

TranscriptParagraphBlock _block({
  required String text,
  required Duration startedAfter,
  required Duration endedAfter,
  required int tokens,
}) => TranscriptParagraphBlock(
  id: TranscriptBlockId.v7(),
  text: text,
  stat: BlockStat(
    startedAt: _t0.add(startedAfter),
    endedAt: _t0.add(endedAfter),
    tokenCount: tokens,
  ),
);

MessageTimelineItem _answer({List<TranscriptParagraphBlock>? blocks}) =>
    MessageTimelineItem(
      id: 'a1',
      role: Role.assistant,
      timestamp: _t0,
      responseId: 0,
      blocks:
          blocks ??
          [
            _block(
              text: 'done',
              startedAfter: Duration.zero,
              endedAfter: const Duration(milliseconds: 800),
              tokens: 20,
            ),
          ],
    );

/// Tall enough for the summary card's facts row.
const _regular = Size(80, 30);

void main() {
  group('MessageDetailsPane', () {
    test('shows a reasoning stub in full with its stat line', () async {
      await testNocterm('reasoning detail', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(agentId: 'primary', selected: _reasoning()),
          ),
        );

        expect(tester.terminalState, containsText('reason'));
        expect(tester.terminalState, containsText('thinking hard'));
        expect(tester.terminalState, containsText('1.2s   51 tok'));
      });
    });

    test('sits on the inspector ground', () async {
      await testNocterm('inspector ground', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(agentId: 'primary', selected: _reasoning()),
          ),
        );

        final size = tester.terminalState.size;
        final corner = tester.terminalState.getCellAt(
          size.width.toInt() - 3,
          size.height.toInt() - 1,
        )!;
        expect(corner.style.backgroundColor, appThemeDefault.surfaceInspector);
      });
    });

    test('shows tool output in Details, arguments behind {}', () async {
      await testNocterm('tool detail', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: _tool())),
        );

        // Details is the default: the tool's pill, its label, cost, and
        // output.
        expect(tester.terminalState, containsText('✓ calculator'));
        expect(tester.terminalState, containsText('Calculated 2+2'));
        expect(tester.terminalState, containsText('Output'));
        expect(tester.terminalState, containsText('4'));
        expect(tester.terminalState, containsText('35ms'));
        expect(tester.terminalState, isNot(containsText('expression')));

        // The arguments live behind the {} tab, its own pinned pane.
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(),
              tab: DetailsTab.properties,
            ),
          ),
        );
        expect(tester.terminalState, containsText('expression'));
        expect(tester.terminalState, containsText('2+2'));
      });
    });

    test('heads each section with a heading and a blank row', () async {
      await testNocterm('section heading', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: _tool())),
        );

        final rows = screenText(tester).split('\n');
        final heading = rows.indexWhere((row) => row.trim() == 'Output');
        expect(rows[heading + 1].trim(), isEmpty);
        expect(rows[heading + 3].trim(), '4');
        expect(screenText(tester), isNot(contains('─')));
        final style = tester.terminalState
            .getCellAt(rows[heading].indexOf('Output'), heading)!
            .style;
        expect(style.color, appThemeDefault.textSecondary);
        expect(style.fontWeight, FontWeight.bold);
      });
    });

    test('draws tool output as it came, not as markdown', () async {
      await testNocterm('verbatim output', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(output: '# Title\n**bold**'),
            ),
          ),
        );

        expect(tester.terminalState, containsText('# Title'));
        expect(tester.terminalState, containsText('**bold**'));
      });
    });

    test('sets verbatim text in a well and leaves prose on the pane', () async {
      Object? backgroundOf(NoctermTester tester, String text) {
        final rows = screenText(tester).split('\n');
        final row = rows.indexWhere((line) => line.contains(text));
        return tester.terminalState
            .getCellAt(rows[row].indexOf(text), row)!
            .style
            .backgroundColor;
      }

      await testNocterm('well', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(output: 'raw out'),
            ),
          ),
        );
        expect(
          backgroundOf(tester, 'raw out'),
          appThemeDefault.surfaceInspectorWell,
        );

        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: _answer())),
        );
        expect(backgroundOf(tester, 'done'), appThemeDefault.surfaceInspector);
      });
    });

    test('keeps a message where it was when Dbg flips', () async {
      await testNocterm('source in place', size: _regular, (tester) async {
        Future<int> columnIn(DetailsView view) async {
          await tester.pumpComponent(
            _themed(
              MessageDetailsPane(
                agentId: 'primary',
                selected: _answer(),
                view: view,
              ),
            ),
          );
          final rows = screenText(tester).split('\n');
          final row = rows.indexWhere((line) => line.contains('done'));
          final column = rows[row].indexOf('done');
          expect(
            tester.terminalState.getCellAt(column, row)!.style.backgroundColor,
            appThemeDefault.surfaceInspector,
          );
          return column;
        }

        expect(
          await columnIn(DetailsView.debug),
          await columnIn(DetailsView.normal),
        );
      });
    });

    test('draws a stored body as it came, not as markdown', () async {
      await testNocterm('stored verbatim', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(
                contribution: const StoredOutputContribution(
                  summary: '',
                  lines: 1,
                  chars: 7,
                ),
              ),
            ),
            tools: _records(const ToolRecordReady('# Title')),
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('# Title'));
      });
    });

    test('shows a message as its raw source in debug', () async {
      await testNocterm('message debug', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _answer(
                blocks: [
                  _block(
                    text: '**loud**',
                    startedAfter: Duration.zero,
                    endedAfter: Duration.zero,
                    tokens: 1,
                  ),
                ],
              ),
              view: DetailsView.debug,
            ),
          ),
        );

        expect(tester.terminalState, containsText('**loud**'));
      });
    });

    test('shows the Dbg switch on Details only', () async {
      await testNocterm('switch per tab', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: _tool())),
        );
        expect(tester.terminalState, containsText('Dbg'));

        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(),
              tab: DetailsTab.properties,
            ),
          ),
        );
        expect(tester.terminalState, isNot(containsText('Dbg')));
      });
    });

    test('flips debug from the card', () async {
      await testNocterm('card switch', size: _regular, (tester) async {
        var toggles = 0;
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(),
              onToggleDebug: () => toggles++,
            ),
          ),
        );

        final rows = screenText(tester).split('\n');
        final row = rows.indexWhere((row) => row.contains('Dbg'));
        await tester.tap(rows[row].indexOf('Dbg'), row);

        expect(toggles, 1);
      });
    });

    test('shows how the command ended on the meta line', () async {
      await testNocterm('tool exit detail', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: ToolActivityTimelineItem(
                id: 't1',
                timestamp: _t0,
                stat: BlockStat(startedAt: _t0, endedAt: _t0),
                toolCall: const ToolCallDefault(
                  id: 'tc1',
                  name: 'bash',
                  arguments: {'command': 'false'},
                ),
                result: const ToolCallFailed(
                  callId: 'tc1',
                  toolName: 'bash',
                  message: 'Exited with code 1.',
                  contribution: ExitContribution(status: ExitedWithCode(1)),
                  elapsedMs: 35,
                ),
              ),
            ),
          ),
        );

        expect(tester.terminalState, containsText('35ms'));
        expect(tester.terminalState, containsText('exit 1'));
      });
    });

    test('labels a failed tool result as an error', () async {
      await testNocterm('tool error detail', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(isError: true),
            ),
          ),
        );

        expect(tester.terminalState, containsText('Error'));
        expect(tester.terminalState, containsText('boom'));
      });
    });

    test('keeps the pill when the pane is too narrow for the title', () async {
      await testNocterm('narrow header', size: const Size(14, 12), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(isError: true),
            ),
          ),
        );

        expect(tester.terminalState, containsText('✗ calculator'));
        expect(tester.terminalState, isNot(containsText('Calculated')));
      });
    });

    test('labels an interrupted tool result as interrupted', () async {
      final item = ToolActivityTimelineItem(
        id: 't1',
        timestamp: _t0,
        stat: BlockStat(startedAt: _t0, endedAt: _t0),
        toolCall: const ToolCallDefault(
          id: 'tc1',
          name: 'calculator',
          arguments: {'expression': '2+2'},
        ),
        labelTemplate: r'Calculated ${expression}',
        result: const ToolCallCanceled(
          callId: 'tc1',
          toolName: 'calculator',
          message: 'stopped',
        ),
      );

      await testNocterm('tool interrupted detail', size: _regular, (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: item)),
        );

        expect(tester.terminalState, containsText('Interrupted'));
      });
    });

    test('labels a call handed back to the background as output', () async {
      // What the call returned is the handoff text, and returning it is a
      // success — the job it left running gets its own row.
      final item = ToolActivityTimelineItem(
        id: 't1',
        timestamp: _t0,
        stat: BlockStat(startedAt: _t0, endedAt: _t0),
        toolCall: const ToolCallDefault(
          id: 'tc1',
          name: 'bash',
          arguments: {'command': 'sleep 30'},
        ),
        labelTemplate: r'Running ${command}',
        result: const ToolCallInBackground(
          callId: 'tc1',
          toolName: 'bash',
          content: 'Still running, in session shell:0.',
        ),
      );

      await testNocterm('tool background detail', size: _regular, (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: item)),
        );

        expect(tester.terminalState, containsText('Output'));
        expect(tester.terminalState, containsText('shell:0'));
      });
    });

    test('shows a running job as still running', () async {
      await testNocterm('background job detail', size: _regular, (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: BackgroundJobTimelineItem(
                id: 'j1',
                timestamp: _t0,
                job: const JobRunningInBackground(
                  identity: ToolCallIdentity(
                    conversationId: 'conversation',
                    agentId: 'agent',
                    responseId: 'r',
                    callId: 'tc1',
                  ),
                  toolName: 'bash',
                ),
              ),
            ),
          ),
        );

        expect(tester.terminalState, containsText('● bash'));
        expect(tester.terminalState, containsText('Still running.'));
      });
    });

    test('shows a settled job as what its report said', () async {
      await testNocterm('background job settled detail', size: _regular, (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: BackgroundJobTimelineItem(
                id: 'j1',
                timestamp: _t0,
                job: const JobRunningInBackground(
                  identity: ToolCallIdentity(
                    conversationId: 'conversation',
                    agentId: 'agent',
                    responseId: 'r',
                    callId: 'tc1',
                  ),
                  toolName: 'bash',
                ),
                settled: const DeliveredJobReport(
                  identity: ToolCallIdentity(
                    conversationId: 'conversation',
                    agentId: 'agent',
                    responseId: 'r',
                    callId: 'tc1',
                  ),
                  toolName: 'bash',
                  succeeded: true,
                  body: 'the whole output',
                ),
              ),
            ),
          ),
        );

        expect(tester.terminalState, containsText('the whole output'));
        expect(tester.terminalState, isNot(containsText('Still running.')));
      });
    });

    // A shell fills Details, but the call keeps its name in the header and its
    // arguments behind {} — losing them the moment a command runs is how you
    // end up looking at an unlabelled terminal.
    test('keeps name and args reachable when a shell fills Details', () async {
      final session = _MockSurface();
      when(() => session.changes).thenAnswer((_) => const Stream.empty());
      when(() => session.screen).thenReturn(null);
      when(() => session.exited).thenReturn(false);
      final shell = _MockShellUseCase();
      when(
        () => shell.watchShell('tc1', agentId: 'primary'),
      ).thenAnswer((_) => Stream.value(ShellCallLive(session)));

      await testNocterm('tool shell detail', (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(name: 'bash'),
            ),
            shell: shell,
          ),
        );
        await tester.pump();

        // The terminal fills Details; the header still names the call.
        expect(tester.terminalState, containsText('bash'));
        expect(tester.terminalState, containsText('Starting'));

        // The arguments are a tab away, not lost to the terminal.
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(name: 'bash'),
              tab: DetailsTab.properties,
            ),
            shell: shell,
          ),
        );
        expect(tester.terminalState, containsText('expression'));
      }, size: const Size(80, 30));
    });

    ToolActivityTimelineItem tallCall() => _tool(
      name: 'bash',
      arguments: {'command': List.filled(20, 'echo one').join('\n')},
    );

    ShellUseCase spawningShellOn() {
      final session = _MockSurface();
      when(() => session.changes).thenAnswer((_) => const Stream.empty());
      when(() => session.screen).thenReturn(null);
      when(() => session.exited).thenReturn(false);
      final shell = _MockShellUseCase();
      when(
        () => shell.watchShell('tc1', agentId: 'primary'),
      ).thenAnswer((_) => Stream.value(ShellCallLive(session)));
      return shell;
    }

    Future<void> wheelDown(NoctermTester tester, {required int over}) async {
      for (var tick = 0; tick < 8; tick++) {
        await tester.sendMouseEvent(
          MouseEvent(
            button: MouseButton.wheelDown,
            x: 2,
            y: over,
            pressed: true,
          ),
        );
      }
      await tester.pump();
    }

    // The terminal fills Details; the command that ran it is reached through
    // the {} tab, not by scrolling past a terminal that has no ceiling.
    test('reaches the shell command through the {} tab', () async {
      await testNocterm('details pane tabs', (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(agentId: 'primary', selected: tallCall()),
            shell: spawningShellOn(),
          ),
        );
        await tester.pump();

        // Details is the terminal, not the command text.
        expect(tester.terminalState, containsText('Starting'));
        expect(tester.terminalState, isNot(containsText('echo one')));

        // The command is behind {}, its own pinned pane.
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: tallCall(),
              tab: DetailsTab.properties,
            ),
            shell: spawningShellOn(),
          ),
        );
        expect(tester.terminalState, containsText('echo one'));
      }, size: const Size(40, 20));
    });

    test('follows the tail once the user has scrolled to it', () async {
      final selection = _Selection(_answer(blocks: [_lines(30)]));

      await testNocterm('details tail follow', (tester) async {
        await tester.pumpComponent(_paneOver(selection));

        expect(tester.terminalState, containsText('Bestie'));
        expect(tester.terminalState, isNot(containsText('line 30')));

        for (var spin = 0; spin < 20; spin++) {
          await wheelDown(tester, over: 6);
        }
        expect(tester.terminalState, containsText('line 30'));

        selection.value = _answer(blocks: [_lines(40)]);
        await tester.pump();

        expect(tester.terminalState, containsText('line 40'));
      }, size: const Size(40, 12));
    });

    test('follows streaming text as it outgrows the pane', () async {
      final selection = _Selection(_thinking(2));

      await testNocterm('details streaming follow', (
        tester,
      ) async {
        await tester.pumpComponent(_paneOver(selection));
        expect(tester.terminalState, containsText('reason'));

        selection.value = _thinking(30);
        await tester.pump();

        expect(tester.terminalState, containsText('line 30'));
      }, size: const Size(40, 12));
    });

    test('opens a streaming item at its tail', () async {
      final selection = _Selection(_answer());

      await testNocterm('details streaming open', (
        tester,
      ) async {
        await tester.pumpComponent(_paneOver(selection));
        expect(tester.terminalState, containsText('Bestie'));

        selection.value = _thinking(30);
        await tester.pump();
        expect(tester.terminalState, containsText('line 30'));

        selection.value = _thinking(40);
        await tester.pump();
        expect(tester.terminalState, containsText('line 40'));
      }, size: const Size(40, 12));
    });

    test('opens a newly selected item on its header', () async {
      final selection = _Selection(_answer(blocks: [_lines(30)]));

      await testNocterm('details reselect resets', (
        tester,
      ) async {
        await tester.pumpComponent(_paneOver(selection));
        for (var spin = 0; spin < 20; spin++) {
          await wheelDown(tester, over: 6);
        }
        expect(tester.terminalState, containsText('line 30'));

        selection.value = _reasoning();
        await tester.pump();

        expect(tester.terminalState, containsText('reason'));
        expect(tester.terminalState, containsText('thinking hard'));
      }, size: const Size(40, 12));
    });

    test('debug view draws the model text instead of the terminal', () async {
      final session = _MockSurface();
      when(() => session.changes).thenAnswer((_) => const Stream.empty());
      when(() => session.screen).thenReturn(null);
      when(() => session.exited).thenReturn(false);
      final shell = _MockShellUseCase();
      when(
        () => shell.watchShell('tc1', agentId: 'primary'),
      ).thenAnswer((_) => Stream.value(ShellCallLive(session)));

      await testNocterm('tool debug view', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(name: 'bash'),
              view: DetailsView.debug,
            ),
            shell: shell,
          ),
        );
        await tester.pump();

        expect(tester.terminalState, isNot(containsText('Model input')));
        expect(tester.terminalState, containsText('4'));
        expect(tester.terminalState, isNot(containsText('Starting')));
        verifyNever(
          () => shell.watchShell(any(), agentId: any(named: 'agentId')),
        );
      });
    });

    test('says how much it is reading while the record is read', () async {
      final shell = _MockShellUseCase();
      when(
        () => shell.watchShell('tc1', agentId: 'primary'),
      ).thenAnswer((_) => Stream.value(const ShellCallReading(bytes: 3 << 20)));

      await testNocterm('reading replay', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(name: 'bash'),
            ),
            shell: shell,
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('reading 3 MB from disk'));
      });
    });

    test('says when the start of a replay is only on disk', () async {
      final shell = _MockShellUseCase();
      when(
        () => shell.watchShell('tc1', agentId: 'primary'),
      ).thenAnswer(
        (_) => Stream.value(
          ShellCallReplay(
            RecordedShell(
              screen: Screen.fromAnsi(
                utf8.encode('tail'),
                rows: 4,
                cols: 20,
                scrollbackBytes: 0,
              ),
              totalLines: 40000,
              totalChars: 1234567,
              clippedAtStart: true,
            ),
          ),
        ),
      );

      await testNocterm('clipped replay', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(name: 'bash'),
            ),
            shell: shell,
          ),
        );
        await tester.pump();

        expect(
          tester.terminalState,
          containsText('earlier output on disk · 1,234,567 chars'),
        );
        expect(tester.terminalState, containsText('tail'));
      });
    });

    test('flipping the view re-parks the scroll at the top', () async {
      await testNocterm('details view reset', (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _answer(blocks: [_lines(30)]),
            ),
          ),
        );
        for (var spin = 0; spin < 20; spin++) {
          await wheelDown(tester, over: 6);
        }
        expect(tester.terminalState, containsText('line 30'));

        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _answer(blocks: [_lines(30)]),
              view: DetailsView.debug,
            ),
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('Bestie'));
        expect(tester.terminalState, containsText('line 1'));
        expect(tester.terminalState, isNot(containsText('line 30')));
      }, size: const Size(40, 12));
    });

    test('leaves no shell heading on a call that holds none', () async {
      await testNocterm('tool no shell', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: _tool())),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('calculator'));
        expect(tester.terminalState, isNot(containsText('Shell')));
      });
    });

    test('shows a job report in full on selection', () async {
      await testNocterm('subagent report detail', size: _regular, (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: JobReportTimelineItem(
                id: 's1',
                timestamp: _t0,
                report: const DeliveredJobReport(
                  identity: ToolCallIdentity(
                    conversationId: 'conversation',
                    agentId: 'agent',
                    responseId: 'r',
                    callId: 'call-1',
                  ),
                  toolName: 'Research',
                  succeeded: true,
                  body: 'the findings',
                ),
              ),
            ),
          ),
        );

        expect(tester.terminalState, containsText('Report'));
        expect(tester.terminalState, containsText('Research'));
        expect(tester.terminalState, containsText('the findings'));
      });
    });

    test('lists the sources a stored body credits', () async {
      await testNocterm('tool sources', size: _regular, (tester) async {
        const stored = StoredOutputContribution(
          summary: '1 topics',
          lines: 1,
          chars: 9,
          sources: [Source(url: 'https://example.com', title: 'Example')],
        );
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(contribution: stored),
            ),
          ),
        );

        expect(tester.terminalState, containsText('Sources'));
        expect(
          tester.terminalState,
          containsText('Example (https://example.com)'),
        );
      });
    });

    test('draws a changed file as a diff under its summary', () async {
      await testNocterm('tool diff', size: _regular, (tester) async {
        const change = DiffContribution(
          path: 'lib/a.dart',
          lines: 5,
          chars: 60,
          added: 1,
          removed: 1,
        );
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(contribution: change),
            ),
            tools: _records(
              const ToolRecordReady(
                '--- a/lib/a.dart\n+++ b/lib/a.dart\n'
                '@@ -3,2 +3,2 @@\n keep\n-cow\n+bull',
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('lib/a.dart  +1 −1'));
        expect(tester.terminalState, containsText('@@ -3,2 +3,2 @@'));
        expect(tester.terminalState, containsText('keep'));
        expect(tester.terminalState, containsText('cow'));
        expect(tester.terminalState, containsText('bull'));
      });
    });

    test('draws a created file as code once it is read', () async {
      await testNocterm('tool created file', size: _regular, (tester) async {
        const created = CreatedFileContribution(
          path: 'lib/new.dart',
          lines: 3,
          chars: 30,
        );
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(contribution: created),
            ),
            tools: _records(
              const ToolRecordReady('void main() {\n  print(1);\n}\n'),
            ),
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('lib/new.dart  +3'));
        expect(tester.terminalState, containsText('1 void main() {'));
        expect(tester.terminalState, containsText('2   print(1);'));
      });
    });

    test('lets a stored body stand in for the output', () async {
      await testNocterm('tool stored body', size: _regular, (tester) async {
        const stored = StoredOutputContribution(
          summary: '2 results',
          lines: 2,
          chars: 16,
        );
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(contribution: stored),
            ),
            tools: _records(const ToolRecordReady('Cows are kind.\n\nBulls.')),
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('2 results'));
        expect(tester.terminalState, containsText('Cows are kind.'));
        expect(tester.terminalState, containsText('Bulls.'));
        expect(tester.terminalState, isNot(containsText('Output')));
      });
    });

    test('says a record is being read before it draws it', () async {
      await testNocterm('tool record reading', size: _regular, (tester) async {
        const created = CreatedFileContribution(
          path: 'lib/new.dart',
          lines: 3,
          chars: 30,
        );
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(contribution: created),
            ),
            tools: _records(const ToolRecordReading(bytes: 2048)),
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('lib/new.dart  +3'));
        expect(tester.terminalState, containsText('from disk'));
      });
    });

    test('says so when a record is gone', () async {
      await testNocterm('tool record gone', size: _regular, (tester) async {
        const created = CreatedFileContribution(
          path: 'lib/new.dart',
          lines: 3,
          chars: 30,
        );
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(contribution: created),
            ),
          ),
        );
        await tester.pump();

        expect(tester.terminalState, containsText('no record on disk'));
      });
    });

    test('stops watching the record once the pane closes', () async {
      final attachments = StreamController<ToolRecordAttachment>();
      final tools = _MockToolsUseCase();
      when(
        () => tools.watchRecord(any(), agentId: any(named: 'agentId')),
      ).thenAnswer((_) => attachments.stream);
      await testNocterm('tool record closed', size: _regular, (tester) async {
        const created = CreatedFileContribution(
          path: 'lib/new.dart',
          lines: 3,
          chars: 30,
        );
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _tool(contribution: created),
            ),
            tools: tools,
          ),
        );
        await tester.pump();
        expect(attachments.hasListener, isTrue);

        await tester.pumpComponent(const SizedBox());
        await Future<void>.delayed(Duration.zero);
        expect(attachments.hasListener, isFalse);
      });
      await attachments.close();
    });

    test('shows an answer message as sender plus telemetry', () async {
      await testNocterm('answer detail', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(MessageDetailsPane(agentId: 'primary', selected: _answer())),
        );

        expect(tester.terminalState, containsText('Bestie'));
        expect(tester.terminalState, containsText('800ms   20 tok'));
      });
    });

    test('sums a multi-block answer into one stat line', () async {
      // One message, several blocks: the reader wants what the answer cost,
      // not what each paragraph of it did.
      await testNocterm('merged stats', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: _answer(
                blocks: [
                  _block(
                    text: 'second',
                    startedAfter: const Duration(seconds: 1),
                    endedAfter: const Duration(seconds: 3),
                    tokens: 30,
                  ),
                  _block(
                    text: 'first',
                    startedAfter: Duration.zero,
                    endedAfter: const Duration(seconds: 2),
                    tokens: 12,
                  ),
                ],
              ),
            ),
          ),
        );

        // Earliest start to latest end, whichever block each came from.
        expect(tester.terminalState, containsText('3.0s   42 tok'));
      });
    });

    test('shows the reasoning a compaction summary was drawn from', () async {
      await testNocterm('compaction reasoning', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: CompactionMarkerTimelineItem(
                id: 'c1',
                timestamp: _t0,
                summary: 'the memory note',
                summaryReasoning: 'why it kept that',
                tokensBefore: 1234,
              ),
            ),
          ),
        );

        expect(tester.terminalState, containsText('Reasoning'));
        expect(tester.terminalState, containsText('why it kept that'));
        expect(tester.terminalState, containsText('Summary'));
      });
    });

    test('copies a selection dragged across the pane', () async {
      final copied = <String>[];
      final platform = _MockOSPlatformRepository();
      when(() => platform.copyToClipboard(any())).thenAnswer((
        invocation,
      ) async {
        copied.add(invocation.positionalArguments.single as String);
      });

      await testNocterm('copy selection', size: _regular, (tester) async {
        await tester.pumpComponent(
          RepositoryProvider<OSPlatformRepository>.value(
            value: platform,
            child: _themed(
              MessageDetailsPane(agentId: 'primary', selected: _reasoning()),
            ),
          ),
        );

        // The header is fixed chrome; the selectable body sits below it.
        await _drag(tester, from: (0, 4), to: (13, 4));

        expect(copied.single, contains('thinking'));
      });
    });

    test('renders notice, model card, and compaction items', () async {
      await testNocterm('non-message items', size: _regular, (tester) async {
        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: NoticeTimelineItem(
                id: 'n1',
                timestamp: _t0,
                text: 'welcome',
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('System'));

        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: ModelCardTimelineItem(
                id: 'm1',
                timestamp: _t0,
                card: const ModelSnapshot.remote(
                  modelId: 'org/model',
                  displayName: 'Model',
                  contextSize: 4096,
                  provider: 'OpenRouter',
                ),
              ),
              tab: DetailsTab.properties,
            ),
          ),
        );
        expect(tester.terminalState, containsText('org/model'));

        await tester.pumpComponent(
          _themed(
            MessageDetailsPane(
              agentId: 'primary',
              selected: CompactionMarkerTimelineItem(
                id: 'c1',
                timestamp: _t0,
                summary: 'the memory note',
                tokensBefore: 1234,
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('Compaction memory'));
        expect(tester.terminalState, containsText('the memory note'));
      });
    });
  });
}
