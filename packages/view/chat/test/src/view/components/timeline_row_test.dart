import 'package:bestie_chat_view/src/view/components/speaker_scope.dart';
import 'package:bestie_chat_view/src/view/components/timeline_roles.dart';
import 'package:bestie_chat_view/src/view/components/timeline_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// The L board's pane: content at 14, measure 56, the bar at 12.
final ChatColumn _hanging = chatColumn(
  width: 84,
  sidePadding: sidePaddingM,
  labelWidth: SpanRoleLabel.width,
);

/// The XS board's pane: the bar on the side padding, content at 4.
final ChatColumn _runIn = chatColumn(
  width: 46,
  sidePadding: sidePaddingXs,
  labelWidth: SpanRoleLabel.width,
);

const _size = Size(84, 6);

/// Three content rows, so the bar and the fill have a height to span.
const _block = Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [Text('one'), Text('two'), Text('three')],
);

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [child, const Text('below')],
    ),
  ),
);

Component _row({
  ChatColumn? column,
  TimelineRole? role,
  bool running = false,
  RowHighlight highlight = RowHighlight.none,
  bool spanSelected = false,
  bool rimmed = false,
  Color? frame,
  Component? lead,
  Component? body,
}) => _themed(
  TimelineRow(
    column: column ?? _hanging,
    role: role,
    running: running,
    highlight: highlight,
    spanSelected: spanSelected,
    rimmed: rimmed,
    frame: frame,
    lead: lead,
    body: body ?? (lead == null ? _block : null),
  ),
);

void main() {
  Cell? cell(NoctermTester tester, int x, int y) =>
      tester.terminalState.getCellAt(x, y);
  List<String> rows(NoctermTester tester) => screenText(tester).split('\n');

  group('TimelineRow hanging', () {
    test('puts the content in the column and labels in the margin', () async {
      await testNocterm('hanging label', size: _size, (tester) async {
        await tester.pumpComponent(_row(role: TimelineRole.agent));

        expect(rows(tester)[0], '    BESTIE    one');
        expect(rows(tester)[1], '              two');
        expect(rows(tester)[3], 'below');
        final label = cell(tester, 4, 0);
        expect(label?.style.color, appThemeDefault.chatAssistant);
        expect(label?.style.fontWeight, FontWeight.bold);
      });
    });

    test('right-aligns every label to the same column', () async {
      await testNocterm('hanging you', size: _size, (tester) async {
        await tester.pumpComponent(_row(role: TimelineRole.user));

        expect(rows(tester)[0], '       YOU    one');
        expect(cell(tester, 7, 0)?.style.color, appThemeDefault.chatUser);
      });
    });

    test("labels the agent's own rows with the name its scope gives, and "
        "another agent's with that agent's", () async {
      await testNocterm('speaker names', size: _size, (tester) async {
        await tester.pumpComponent(
          SpeakerScope(
            name: const AgentName('SCOUT'),
            child: _row(role: TimelineRole.agent),
          ),
        );
        expect(rows(tester)[0], '     SCOUT    one');

        await tester.pumpComponent(
          SpeakerScope(
            name: const AgentName('SCOUT'),
            child: _row(role: const PeerRole(primaryAgentName)),
          ),
        );
        expect(rows(tester)[0], '    BESTIE    one');
        expect(cell(tester, 4, 0)?.style.color, appThemeDefault.chatAssistant);

        await tester.pumpComponent(
          SpeakerScope(
            name: const AgentName('TESTS'),
            child: _row(role: TimelineRole.agent),
          ),
        );
        expect(rows(tester)[0], '     TESTS    one');
      });
    });

    test('colors a system label in the system role', () async {
      await testNocterm('system label', size: _size, (tester) async {
        await tester.pumpComponent(_row(role: TimelineRole.system));

        expect(rows(tester)[0], '    SYSTEM    one');
        expect(cell(tester, 4, 0)?.style.color, appThemeDefault.chatSystem);
      });
    });

    test("takes the column's width when given none", () async {
      await testNocterm('unbounded width', size: _size, (tester) async {
        await tester.pumpComponent(
          _themed(
            Row(
              children: [
                TimelineRow(
                  column: _hanging,
                  role: TimelineRole.user,
                  running: false,
                  highlight: RowHighlight.selected,
                  rimmed: true,
                  frame: appThemeDefault.danger.text,
                  body: _block,
                ),
              ],
            ),
          ),
        );

        expect(rows(tester)[1], contains('┃ one'));
        expect(cell(tester, _hanging.contentRight, 1)?.char, '┃');
      });
    });

    test('leaves the margin blank when the row continues a turn', () async {
      await testNocterm('no label', size: _size, (tester) async {
        await tester.pumpComponent(_row());

        expect(rows(tester)[0], '              one');
      });
    });

    test('lights the spinner slot while the turn runs', () async {
      await testNocterm('spinner slot', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(role: TimelineRole.agent, running: true),
        );

        expect(cell(tester, 1, 0)?.style.color, appThemeDefault.info.text);
        expect(rows(tester)[0], endsWith('BESTIE    one'));

        await tester.pumpComponent(_row(role: TimelineRole.agent));
        expect(cell(tester, 1, 0)?.style.color, isNull);
      });
    });

    test('keeps a blank cell between the spinner and the chip', () async {
      await testNocterm('spinner beside chip', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(
            role: TimelineRole.agent,
            running: true,
            highlight: RowHighlight.selected,
          ),
        );

        expect(cell(tester, 1, 0)?.style.color, appThemeDefault.info.text);
        expect(cell(tester, 2, 0)?.char, ' ');
        expect(
          cell(tester, 2, 0)?.style.backgroundColor,
          appThemeDefault.surfaceSelected,
        );
        expect(
          cell(tester, 3, 0)?.style.backgroundColor,
          appThemeDefault.accent.solid,
        );
      });
    });

    test(
      'selected block: the gutter fills, the content keeps its ground, focus '
      'bar, and a chip',
      () async {
        await testNocterm('selected block', size: _size, (tester) async {
          await tester.pumpComponent(
            _row(role: TimelineRole.agent, highlight: RowHighlight.selected),
          );

          expect(rows(tester)[0], '    BESTIE  ┃ one');
          final chip = cell(tester, 3, 0);
          expect(chip?.style.backgroundColor, appThemeDefault.accent.solid);
          expect(
            cell(tester, 4, 0)?.style.color,
            appThemeDefault.accent.onSolid,
          );
          expect(cell(tester, 4, 0)?.style.fontWeight, FontWeight.bold);
          expect(
            cell(tester, 10, 0)?.style.backgroundColor,
            appThemeDefault.accent.solid,
          );
          expect(
            cell(tester, 11, 0)?.style.backgroundColor,
            appThemeDefault.surfaceSelected,
          );

          for (final y in [0, 1, 2]) {
            final bar = cell(tester, 12, y);
            expect(bar?.char, TimelineRow.barGlyph, reason: 'row $y');
            expect(bar?.style.color, appThemeDefault.borderFocus);
          }

          for (final y in [0, 1, 2]) {
            for (final x in [0, 11]) {
              expect(
                cell(tester, x, y)?.style.backgroundColor,
                appThemeDefault.surfaceSelected,
                reason: 'gutter $x, row $y',
              );
            }
            for (final x in [12, 13, 14, 40, 69, 70, 79]) {
              expect(
                cell(tester, x, y)?.style.backgroundColor,
                isNull,
                reason: 'column $x, row $y',
              );
            }
          }
        });
      },
    );

    test('a selection elsewhere in the turn chips the label alone', () async {
      await testNocterm('turn selected', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(role: TimelineRole.agent, spanSelected: true),
        );

        expect(
          cell(tester, 4, 0)?.style.backgroundColor,
          appThemeDefault.accent.solid,
        );
        expect(cell(tester, 12, 0)?.char, isNot(TimelineRow.barGlyph));
        expect(cell(tester, 40, 1)?.style.backgroundColor, isNull);
      });
    });

    test(
      'a selected row that continues a turn has the bar from row 0',
      () async {
        await testNocterm('selected unlabelled', size: _size, (tester) async {
          await tester.pumpComponent(_row(highlight: RowHighlight.selected));

          expect(cell(tester, 12, 0)?.char, TimelineRow.barGlyph);
          expect(
            cell(tester, 5, 0)?.style.backgroundColor,
            appThemeDefault.surfaceSelected,
          );
        });
      },
    );

    test(
      'a lead sits on the first row and the body a blank row beneath it',
      () async {
        await testNocterm('lead and body', size: _size, (tester) async {
          await tester.pumpComponent(
            _row(
              role: TimelineRole.agent,
              highlight: RowHighlight.selected,
              lead: const Text('· Thought for 1.2s'),
              body: _block,
            ),
          );

          expect(rows(tester)[0], '    BESTIE  ┃ · Thought for 1.2s');
          expect(
            cell(tester, 10, 0)?.style.backgroundColor,
            appThemeDefault.accent.solid,
          );
          expect(rows(tester)[1], '            ┃');
          expect(rows(tester)[2], '            ┃ one');
          expect(rows(tester)[4], '            ┃ three');
          expect(
            cell(tester, 11, 4)?.style.backgroundColor,
            appThemeDefault.surfaceSelected,
          );
          expect(cell(tester, 14, 4)?.style.backgroundColor, isNull);
          expect(rows(tester)[5], 'below');
        });
      },
    );

    test('a selected one-row body fills the gutter as a block does', () async {
      await testNocterm('selected one-row body', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(
            role: TimelineRole.user,
            highlight: RowHighlight.selected,
            body: const Text('hi there'),
          ),
        );

        expect(rows(tester)[0], '       YOU  ┃ hi there');
        expect(
          cell(tester, 11, 0)?.style.backgroundColor,
          appThemeDefault.surfaceSelected,
        );
        expect(cell(tester, 14, 0)?.style.backgroundColor, isNull);
        expect(rows(tester)[1], 'below');
      });
    });

    test('a selected lead fills the gutter alone', () async {
      await testNocterm('selected line', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(
            highlight: RowHighlight.selected,
            lead: const Text('✓ Ran it'),
          ),
        );

        expect(
          cell(tester, 0, 0)?.style.backgroundColor,
          appThemeDefault.surfaceSelected,
        );
        expect(cell(tester, 14, 0)?.style.backgroundColor, isNull);
        expect(cell(tester, 12, 0)?.char, TimelineRow.barGlyph);
        expect(rows(tester)[1], 'below');
      });
    });

    test('hover fills the gutter and draws the subtle bar', () async {
      await testNocterm('hovered', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(role: TimelineRole.user, highlight: RowHighlight.hovered),
        );

        expect(
          cell(tester, 11, 1)?.style.backgroundColor,
          appThemeDefault.surfaceHover,
        );
        expect(cell(tester, 14, 1)?.style.backgroundColor, isNull);
        expect(cell(tester, 12, 0)?.char, TimelineRow.barGlyph);
        expect(cell(tester, 12, 1)?.char, TimelineRow.barGlyph);
        expect(cell(tester, 12, 1)?.style.color, appThemeDefault.borderSubtle);
        expect(
          cell(tester, 9, 0)?.style.backgroundColor,
          appThemeDefault.surfaceHover,
        );
      });
    });

    test('rimmed without a frame keeps the rows and draws nothing', () async {
      await testNocterm('rimmed', size: _size, (tester) async {
        await tester.pumpComponent(_row(role: TimelineRole.user, rimmed: true));

        expect(rows(tester)[0], '       YOU');
        expect(rows(tester)[1], '              one');
        expect(rows(tester)[4], '');
        expect(rows(tester)[5], 'below');
      });
    });

    test(
      'framed: a heavy box in the frame color and a chip in the danger role',
      () async {
        await testNocterm('framed', size: _size, (tester) async {
          await tester.pumpComponent(
            _row(
              role: TimelineRole.user,
              highlight: RowHighlight.selected,
              rimmed: true,
              frame: appThemeDefault.danger.text,
            ),
          );

          final corner = cell(tester, 12, 0);
          expect(corner?.char, '┏');
          expect(corner?.style.color, appThemeDefault.danger.text);
          expect(
            cell(tester, 10, 0)?.style.backgroundColor,
            appThemeDefault.danger.solid,
          );
          expect(
            cell(tester, 11, 0)?.style.backgroundColor,
            appThemeDefault.surfaceSelected,
          );
          expect(cell(tester, 13, 0)?.char, '━');
          expect(cell(tester, 13, 0)?.style.color, appThemeDefault.danger.text);
          expect(cell(tester, 70, 0)?.char, '┓');
          expect(cell(tester, 12, 1)?.char, '┃');
          expect(cell(tester, 70, 1)?.char, '┃');
          expect(cell(tester, 12, 4)?.char, '┗');
          expect(
            cell(tester, 9, 0)?.style.backgroundColor,
            appThemeDefault.danger.solid,
          );
          expect(
            cell(tester, 9, 0)?.style.color,
            appThemeDefault.danger.onSolid,
          );
          expect(cell(tester, 14, 1)?.style.backgroundColor, isNull);
          expect(rows(tester)[1], contains('┃ one'));
        });
      },
    );

    test('an unlabelled framed row keeps the corner', () async {
      await testNocterm('framed unlabelled', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(
            highlight: RowHighlight.selected,
            rimmed: true,
            frame: appThemeDefault.danger.text,
          ),
        );

        expect(cell(tester, 12, 0)?.char, '┏');
        expect(cell(tester, 12, 0)?.style.color, appThemeDefault.danger.text);
      });
    });
  });

  group('TimelineRow run-in', () {
    test('a block puts its label on a row of its own', () async {
      await testNocterm('run-in block', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(column: _runIn, role: TimelineRole.agent),
        );

        expect(rows(tester)[0], '    BESTIE');
        expect(rows(tester)[1], '    one');
        expect(rows(tester)[4], 'below');
      });
    });

    test(
      "a lead shares the label's row and the body starts a blank row under it",
      () async {
        await testNocterm('run-in lead and body', size: _size, (tester) async {
          await tester.pumpComponent(
            _row(
              column: _runIn,
              role: TimelineRole.agent,
              lead: const Text('· Thought for 1.2s'),
              body: _block,
            ),
          );

          expect(rows(tester)[0], '    BESTIE   · Thought for 1.2s');
          expect(rows(tester)[1], '');
          expect(rows(tester)[2], '    one');
          expect(rows(tester)[4], '    three');
          expect(rows(tester)[5], 'below');
        });
      },
    );

    test('a run-in spinner sits a blank cell left of the bar', () async {
      await testNocterm('run-in spinner beside chip', size: _size, (
        tester,
      ) async {
        await tester.pumpComponent(
          _row(
            column: _runIn,
            role: TimelineRole.agent,
            running: true,
            highlight: RowHighlight.selected,
            lead: const Text('▸ Thought'),
          ),
        );

        expect(cell(tester, 0, 0)?.style.color, appThemeDefault.info.text);
        expect(cell(tester, 1, 0)?.char, ' ');
        expect(cell(tester, 2, 0)?.char, TimelineRow.barGlyph);
        expect(cell(tester, 2, 0)?.style.color, appThemeDefault.borderFocus);
        expect(cell(tester, 3, 0)?.char, ' ');
        expect(
          cell(tester, 3, 0)?.style.backgroundColor,
          isNot(appThemeDefault.accent.solid),
        );
        expect(
          cell(tester, 4, 0)?.style.backgroundColor,
          appThemeDefault.accent.solid,
        );
        expect(cell(tester, 5, 0)?.char, 'B');
        expect(
          cell(tester, 11, 0)?.style.backgroundColor,
          appThemeDefault.accent.solid,
        );
      });
    });

    test('a single row runs in beside its label', () async {
      await testNocterm('run-in line', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(
            column: _runIn,
            role: TimelineRole.agent,
            running: true,
            lead: const Text('▸ Thought'),
          ),
        );

        expect(rows(tester)[0], endsWith('BESTIE   ▸ Thought'));
        expect(cell(tester, 0, 0)?.style.color, appThemeDefault.info.text);
        expect(cell(tester, 4, 0)?.char, 'B');
        expect(rows(tester)[1], 'below');
      });
    });

    test(
      'selected: the bar sits on the side padding and the chip at the content',
      () async {
        await testNocterm('run-in selected', size: _size, (tester) async {
          await tester.pumpComponent(
            _row(
              column: _runIn,
              role: TimelineRole.user,
              highlight: RowHighlight.selected,
            ),
          );

          for (final y in [0, 1]) {
            expect(
              cell(tester, 1, y)?.style.backgroundColor,
              appThemeDefault.surfaceSelected,
            );
          }
          expect(cell(tester, 2, 0)?.char, TimelineRow.barGlyph);
          expect(cell(tester, 2, 1)?.char, TimelineRow.barGlyph);
          expect(
            cell(tester, 3, 0)?.style.backgroundColor,
            isNot(appThemeDefault.accent.solid),
          );
          expect(
            cell(tester, 4, 0)?.style.backgroundColor,
            appThemeDefault.accent.solid,
          );
          expect(
            cell(tester, 8, 0)?.style.backgroundColor,
            appThemeDefault.accent.solid,
          );
          expect(rows(tester)[0], '  ┃  YOU');
          expect(cell(tester, 43, 1)?.style.backgroundColor, isNull);
        });
      },
    );

    test('framed: the label is set into the top rule', () async {
      await testNocterm('run-in framed', size: _size, (tester) async {
        await tester.pumpComponent(
          _row(
            column: _runIn,
            role: TimelineRole.user,
            rimmed: true,
            frame: appThemeDefault.danger.text,
          ),
        );

        expect(rows(tester)[0], startsWith('  ┏━ YOU ━'));
        expect(rows(tester)[1], startsWith('  ┃ one'));
        expect(cell(tester, 5, 0)?.style.color, appThemeDefault.chatUser);
      });
    });

    test('an unlabelled block starts on row 0', () async {
      await testNocterm('run-in continued', size: _size, (tester) async {
        await tester.pumpComponent(_row(column: _runIn));

        expect(rows(tester)[0], '    one');
      });
    });
  });
}
