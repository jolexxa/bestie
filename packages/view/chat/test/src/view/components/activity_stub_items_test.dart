import 'package:bestie_chat_view/src/view/components/activity_stub_items.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

final _t0 = DateTime.utc(2026);

/// Every rendered row below the first that has anything on it — empty when
/// the component drew a single line.
List<String> _rowsBelowTheFirst(NoctermTester tester) => tester.terminalState
    .getText()
    .split('\n')
    .skip(1)
    .map((row) => row.trim())
    .where((row) => row.isNotEmpty)
    .toList();

void main() {
  group('ActivityStubItemView / a tool call', () {
    ToolActivityTimelineItem tool({
      JobProgress? progress,
      bool running = false,
      bool isError = false,
      bool interrupted = false,
      String? label = r'Calculated ${expression}',
      Map<String, Object?> arguments = const {'expression': '2+2'},
    }) => ToolActivityTimelineItem(
      id: 't1',
      timestamp: _t0,
      stat: BlockStat(startedAt: _t0, endedAt: _t0),
      toolCall: ToolCallDefault(
        id: 'tc1',
        name: 'calculator',
        arguments: arguments,
      ),
      progress: progress,
      labelTemplate: label,
      running: running,
      result: running || interrupted
          ? null
          : isError
          ? const ToolCallFailed(
              callId: 'tc1',
              toolName: 'calculator',
              message: 'boom',
            )
          : const ToolCallSucceeded(
              callId: 'tc1',
              toolName: 'calculator',
              content: '4',
            ),
    );

    test('only a measured live tool shows a progress bar', () async {
      await testNocterm('tool progress', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              tool(
                running: true,
                progress: const JobProgress(
                  'Reading image',
                  completed: 1,
                  total: 2,
                ),
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('Reading image'));
        expect(_rowsBelowTheFirst(tester).isNotEmpty, isTrue);
      });
    });
    test('renders the interpolated label with a success glyph', () async {
      await testNocterm('tool success', (tester) async {
        await tester.pumpComponent(_themed(ActivityStubItemView(tool())));
        expect(tester.terminalState, containsText('Calculated'));
        expect(tester.terminalState, containsText('2+2'));
        expect(tester.terminalState, containsText('✓'));
      });
    });

    // A stub is an index entry into the details pane, so it costs one row
    // whatever it was called with — a script pasted into `bash` would
    // otherwise push the rest of the conversation off the screen.
    test('flattens a multi-line argument onto its one row', () async {
      await testNocterm('tool multiline argument', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              tool(
                label: r'Ran ${command}',
                arguments: const {
                  'command': 'echo one\necho two\necho three',
                },
              ),
            ),
          ),
        );

        expect(
          tester.terminalState,
          containsText('Ran echo one echo two echo three'),
        );
        expect(_rowsBelowTheFirst(tester), <String>[]);
      });
    });

    test('ellipsizes an argument too long for its one row', () async {
      await testNocterm('tool long argument', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              tool(
                label: r'Ran ${command}',
                arguments: {'command': 'echo ${'x' * 200}'},
              ),
            ),
          ),
        );

        expect(tester.terminalState, containsText('…'));
        expect(_rowsBelowTheFirst(tester), <String>[]);
      });
    });

    test('spins a live call rather than settling on a glyph', () async {
      await testNocterm('tool running', (tester) async {
        await tester.pumpComponent(
          _themed(ActivityStubItemView(tool(running: true))),
        );
        expect(tester.terminalState, containsText('Calculated'));
        // None of the settled outcomes have been decided yet.
        expect(tester.terminalState, isNot(containsText('✓')));
        expect(tester.terminalState, isNot(containsText('✗')));
        expect(tester.terminalState, isNot(containsText('⚠')));
      });
    });

    test('marks an errored call with a failure glyph', () async {
      await testNocterm('tool error', (tester) async {
        await tester.pumpComponent(
          _themed(ActivityStubItemView(tool(isError: true))),
        );
        expect(tester.terminalState, containsText('✗'));
      });
    });

    test(
      'marks an interrupted call (no result, not live) with a warning glyph',
      () async {
        await testNocterm('tool interrupted', (tester) async {
          await tester.pumpComponent(
            _themed(ActivityStubItemView(tool(interrupted: true))),
          );
          expect(tester.terminalState, containsText('⚠'));
          expect(tester.terminalState, isNot(containsText('✓')));
        });
      },
    );

    test('falls back to the tool name without a template', () async {
      await testNocterm('tool no template', (tester) async {
        await tester.pumpComponent(
          _themed(ActivityStubItemView(tool(label: null))),
        );
        expect(tester.terminalState, containsText('calculator'));
      });
    });

    test('keeps the label beside the first line of a tall value', () async {
      // A shell command runs to many lines. Centering the literal against it
      // strands `Ran` in the middle of the script it introduces.
      await testNocterm('tool multiline label', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              ToolActivityTimelineItem(
                id: 't1',
                timestamp: _t0,
                stat: BlockStat(startedAt: _t0, endedAt: _t0),
                toolCall: const ToolCallDefault(
                  id: 'tc1',
                  name: 'bash',
                  arguments: {'command': 'count=1\nsleep 1\ndone'},
                ),
                labelTemplate: r'Ran ${command}',
                result: const ToolCallSucceeded(
                  callId: 'tc1',
                  toolName: 'bash',
                  content: '1',
                ),
              ),
            ),
          ),
        );

        final rows = tester.toSnapshot().split('\n');
        expect(rows.first, contains('Ran'));
        expect(rows.first, contains('count=1'));
      });
    });

    test('marks a call whose job runs on as succeeded', () async {
      // The call ran and answered; what its job goes on to do is reported by
      // the job's own row, not by this one.
      await testNocterm('tool in background', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              ToolActivityTimelineItem(
                id: 't1',
                timestamp: _t0,
                stat: BlockStat(startedAt: _t0, endedAt: _t0),
                toolCall: const ToolCallDefault(
                  id: 'tc1',
                  name: 'subagent',
                  arguments: {'title': 'Research'},
                ),
                labelTemplate: r'Started subagent: ${title}',
                result: const ToolCallInBackground(
                  callId: 'tc1',
                  toolName: 'subagent',
                  content: 'dispatched',
                ),
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('✓'));
        expect(tester.terminalState, isNot(containsText('●')));
      });
    });
  });

  group('ActivityStubItemView / a job that ran on', () {
    BackgroundJobTimelineItem job({DeliveredJobReport? settled}) =>
        BackgroundJobTimelineItem(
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
            labelTemplate: r'Running ${command}',
            labelArguments: {'command': 'sleep 30'},
          ),
          settled: settled,
        );

    DeliveredJobReport report({required bool succeeded}) => DeliveredJobReport(
      identity: const ToolCallIdentity(
        conversationId: 'conversation',
        agentId: 'agent',
        responseId: 'r',
        callId: 'tc1',
      ),
      toolName: 'bash',
      succeeded: succeeded,
      body: 'done',
    );

    test('reads as live while the job is still going', () async {
      await testNocterm('job running', (tester) async {
        await tester.pumpComponent(_themed(ActivityStubItemView(job())));

        expect(tester.terminalState, containsText('Running'));
        expect(tester.terminalState, containsText('sleep 30'));
        expect(tester.terminalState, isNot(containsText('✓')));
      });
    });

    test('settles to a success glyph once its report lands', () async {
      await testNocterm('job settled ok', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(job(settled: report(succeeded: true))),
          ),
        );

        expect(tester.terminalState, containsText('✓'));
        // Its own label, not the report's — the report has its own row.
        expect(tester.terminalState, containsText('Running'));
      });
    });

    test('settles to a failure glyph when the job failed', () async {
      await testNocterm('job settled failed', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(job(settled: report(succeeded: false))),
          ),
        );

        expect(tester.terminalState, containsText('✗'));
      });
    });

    test('falls back to the tool name without a stamped label', () async {
      await testNocterm('job no label', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              BackgroundJobTimelineItem(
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

        expect(tester.terminalState, containsText('bash'));
      });
    });
  });

  group('ActivityStubItemView / a settled report', () {
    JobReportTimelineItem item(DeliveredJobReport report) =>
        JobReportTimelineItem(id: 's1', timestamp: _t0, report: report);

    test('renders the stamped label with a success glyph', () async {
      await testNocterm('job report ok', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              item(
                const DeliveredJobReport(
                  identity: ToolCallIdentity(
                    conversationId: 'conversation',
                    agentId: 'agent',
                    responseId: 'r',
                    callId: 'call-1',
                  ),
                  toolName: 'subagent',
                  succeeded: true,
                  body: 'done',
                  labelTemplate: r'Subagent finished: ${title}',
                  labelArguments: {'title': 'Research'},
                ),
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('Subagent finished'));
        expect(tester.terminalState, containsText('Research'));
        expect(tester.terminalState, containsText('✓'));
      });
    });

    test('renders the stamped failure label with a failure glyph', () async {
      await testNocterm('job report failed', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              item(
                const DeliveredJobReport(
                  identity: ToolCallIdentity(
                    conversationId: 'conversation',
                    agentId: 'agent',
                    responseId: 'r',
                    callId: 'call-1',
                  ),
                  toolName: 'subagent',
                  succeeded: false,
                  body: 'x',
                  labelTemplate: r'Subagent failed: ${title}',
                  labelArguments: {'title': 'Lookup'},
                ),
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('Subagent failed'));
        expect(tester.terminalState, containsText('Lookup'));
        expect(tester.terminalState, containsText('✗'));
      });
    });

    test('falls back to the tool name without a stamped label', () async {
      await testNocterm('job report no label', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              item(
                const DeliveredJobReport(
                  identity: ToolCallIdentity(
                    conversationId: 'conversation',
                    agentId: 'agent',
                    responseId: 'r',
                    callId: 'call-1',
                  ),
                  toolName: 'shell',
                  succeeded: true,
                  body: 'done',
                ),
              ),
            ),
          ),
        );
        expect(tester.terminalState, containsText('shell'));
      });
    });
  });

  // One view serves all three kinds of labelled row, so it takes the base
  // type and has to answer for the kinds that carry no label. Drawing nothing
  // is the answer: a row that has no stub is not a blank stub.
  group('ActivityStubItemView / a row that carries no label', () {
    test('draws nothing at all', () async {
      await testNocterm('stub without a label', (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              NoticeTimelineItem(id: 'n1', timestamp: _t0, text: 'welcome'),
            ),
          ),
        );

        expect(tester.terminalState.getText().trim(), '');
      });
    });
  });

  group('ActivityStubItemView / its trailing fact', () {
    ToolActivityTimelineItem failedRun({
      String command = 'dart analyze',
      bool running = false,
    }) => ToolActivityTimelineItem(
      id: 't1',
      timestamp: _t0,
      stat: BlockStat(startedAt: _t0, endedAt: _t0),
      toolCall: ToolCallDefault(
        id: 'tc1',
        name: 'bash',
        arguments: {'command': command},
      ),
      labelTemplate: r'Failed to run ${command}',
      running: running,
      result: running
          ? null
          : const ToolCallFailed(
              callId: 'tc1',
              toolName: 'bash',
              message: 'exit 3',
              contribution: ExitContribution(status: ExitedWithCode(3)),
            ),
    );

    String firstRow(NoctermTester tester) =>
        tester.terminalState.getText().split('\n').first.trimRight();

    test('ends the row with the exit, right-aligned', () async {
      await testNocterm(
        'fact right-aligned',
        size: const Size(40, 1),
        (tester) async {
          await tester.pumpComponent(
            _themed(ActivityStubItemView(failedRun())),
          );
          final row = firstRow(tester);
          expect(row, endsWith('exit 3'));
          expect(row.length, 40);
          final exitCell = tester.terminalState.getCellAt(34, 0)!;
          expect(exitCell.style.color, appThemeDefault.danger.text);
          expect(exitCell.style.fontWeight, FontWeight.bold);
        },
      );
    });

    test('cuts the label short before it gives up the fact', () async {
      await testNocterm(
        'fact survives a narrow row',
        size: const Size(20, 1),
        (tester) async {
          await tester.pumpComponent(
            _themed(ActivityStubItemView(failedRun(command: 'x' * 80))),
          );
          final row = firstRow(tester);
          expect(row, endsWith('…  exit 3'));
          expect(_rowsBelowTheFirst(tester), <String>[]);
        },
      );
    });

    test('counts an edit in the diff signs', () async {
      await testNocterm('fact diff', size: const Size(40, 1), (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              ToolActivityTimelineItem(
                id: 't1',
                timestamp: _t0,
                stat: BlockStat(startedAt: _t0, endedAt: _t0),
                toolCall: const ToolCallDefault(
                  id: 'tc1',
                  name: 'edit',
                  arguments: {'path': 'lib/fuzzy.dart'},
                ),
                labelTemplate: r'Edited ${path:basename}',
                result: const ToolCallSucceeded(
                  callId: 'tc1',
                  toolName: 'edit',
                  content: '',
                  contribution: DiffContribution(
                    path: 'lib/fuzzy.dart',
                    lines: 3,
                    chars: 30,
                    added: 2,
                    removed: 1,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(firstRow(tester), endsWith('Edited fuzzy.dart${' ' * 16}+2 −1'));
        expect(
          tester.terminalState.getCellAt(35, 0)!.style.color,
          appThemeDefault.diffAddedSign,
        );
        expect(
          tester.terminalState.getCellAt(38, 0)!.style.color,
          appThemeDefault.diffRemovedSign,
        );
      });
    });

    test('offers Esc Stop on a running row that can stop', () async {
      var stops = 0;
      await testNocterm('fact stop', size: const Size(40, 1), (tester) async {
        await tester.pumpComponent(
          _themed(
            ActivityStubItemView(
              failedRun(running: true),
              onStop: () => stops++,
            ),
          ),
        );
        final row = firstRow(tester);
        expect(row, endsWith('Esc Stop'));
        await tester.tap(row.indexOf('Stop'), 0);
        expect(stops, 1);
      });
    });

    test('keeps quiet on a running row Esc would not stop', () async {
      await testNocterm('fact no stop', size: const Size(40, 1), (
        tester,
      ) async {
        await tester.pumpComponent(
          _themed(ActivityStubItemView(failedRun(running: true))),
        );
        expect(tester.terminalState, isNot(containsText('Esc')));
      });
    });
  });

  group('ActivityStubItemView / its label inks', () {
    ToolActivityTimelineItem ran() => ToolActivityTimelineItem(
      id: 't1',
      timestamp: _t0,
      stat: BlockStat(startedAt: _t0, endedAt: _t0),
      toolCall: const ToolCallDefault(
        id: 'tc1',
        name: 'bash',
        arguments: {'command': 'ls'},
      ),
      labelTemplate: r'Ran ${command}',
      result: const ToolCallSucceeded(
        callId: 'tc1',
        toolName: 'bash',
        content: '',
      ),
    );

    test('mutes the words and raises the argument', () async {
      await testNocterm('label inks', size: const Size(20, 1), (tester) async {
        await tester.pumpComponent(_themed(ActivityStubItemView(ran())));
        final glyph = tester.terminalState.getCellAt(0, 0)!;
        final word = tester.terminalState.getCellAt(2, 0)!;
        final value = tester.terminalState.getCellAt(6, 0)!;
        expect(glyph.style.color, appThemeDefault.success.text);
        expect(glyph.style.fontWeight, FontWeight.bold);
        expect(word.style.color, appThemeDefault.textMuted);
        expect(value.style.color, appThemeDefault.textSecondary);
      });
    });

    test('brightens and bolds the label when selected', () async {
      await testNocterm(
        'label inks selected',
        size: const Size(20, 1),
        (tester) async {
          await tester.pumpComponent(
            _themed(ActivityStubItemView(ran(), selected: true)),
          );
          final word = tester.terminalState.getCellAt(2, 0)!;
          final value = tester.terminalState.getCellAt(6, 0)!;
          expect(word.style.color, appThemeDefault.text);
          expect(word.style.fontWeight, FontWeight.bold);
          expect(value.style.color, appThemeDefault.textSecondary);
          expect(value.style.fontWeight, FontWeight.bold);
        },
      );
    });
  });
}
