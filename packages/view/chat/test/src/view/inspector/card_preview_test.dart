import 'dart:convert';

import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_chat_view/src/view/inspector/card_preview.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:shell_repository/shell_repository.dart';
import 'package:terminal_screen/terminal_screen.dart';
import 'package:test/test.dart';
import 'package:vt_parser/vt_parser.dart';

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

class _MockSurface extends Mock implements TerminalSurface {}

const _size = Size(40, 16);

Component _preview(
  ItemDetails details, {
  ToolRecordAttachment record = const ToolRecordNone(),
  ShellCallAttachment shell = const ShellCallNone(),
}) {
  final shells = _MockShellUseCase();
  when(
    () => shells.watchShell(any(), agentId: any(named: 'agentId')),
  ).thenAnswer((_) => Stream.value(shell));
  final tools = _MockToolsUseCase();
  when(
    () => tools.watchRecord(any(), agentId: any(named: 'agentId')),
  ).thenAnswer((_) => Stream.value(record));
  return RepositoryProvider<ShellUseCase>.value(
    value: shells,
    child: RepositoryProvider<ToolsUseCase>.value(
      value: tools,
      child: AppTheme(
        data: appThemeDefault,
        child: TuiTheme(
          data: appThemeDefault.tui,
          child: SizeClassProvider(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [CardPreview(details: details, agentId: 'primary')],
            ),
          ),
        ),
      ),
    ),
  );
}

ItemDetails _details({
  List<DetailSection> properties = const [],
  List<DetailSection> content = const [],
  String? shellCallId,
}) => ItemDetails(
  title: 'Step',
  accent: DetailAccent.normal,
  properties: properties,
  content: content,
  shellCallId: shellCallId,
);

String _numbered(int count) =>
    [for (var line = 1; line <= count; line++) 'line $line'].join('\n');

List<String> _rows(NoctermTester tester) =>
    screenText(tester).split('\n').map((row) => row.trimRight()).toList();

Cell _cellOf(NoctermTester tester, String text) {
  final rows = _rows(tester);
  final row = rows.indexWhere((line) => line.contains(text));
  return tester.terminalState.getCellAt(rows[row].indexOf(text), row)!;
}

void main() {
  group('CardPreview', () {
    test(
      'lists the first facts on a line each and stands in for the rest',
      () async {
        await testNocterm('preview facts', size: _size, (tester) async {
          await tester.pumpComponent(
            _preview(
              _details(
                properties: const [
                  FactsSection([
                    DetailFact('path', 'lib/a.dart'),
                    DetailFact('command', 'echo one\necho two'),
                    DetailFact('cwd', '/home/cow'),
                    DetailFact('timeout', '30s'),
                  ]),
                ],
              ),
            ),
          );

          final rows = _rows(tester);
          expect(rows[0], 'path: lib/a.dart');
          expect(rows[1], 'command: echo one');
          expect(rows[2], 'cwd: /home/cow');
          expect(rows[3], CardPreview.more);
          expect(rows[4], isEmpty);
          expect(
            _cellOf(tester, 'path').style.color,
            appThemeDefault.textMuted,
          );
          expect(
            _cellOf(tester, CardPreview.more).style.color,
            appThemeDefault.textFaint,
          );
        });
      },
    );

    test('shows short text whole, after the facts', () async {
      await testNocterm('preview short', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              properties: const [
                FactsSection([DetailFact('path', 'lib/a.dart')]),
              ],
              content: [TextSection(_numbered(3))],
            ),
          ),
        );

        final rows = _rows(tester);
        expect(rows[0], 'path: lib/a.dart');
        expect(rows[1], isEmpty);
        expect(rows.sublist(2, 5), ['line 1', 'line 2', 'line 3']);
        expect(screenText(tester), isNot(contains(CardPreview.opens)));
        expect(
          _cellOf(tester, 'line 1').style.color,
          appThemeDefault.textMuted,
        );
      });
    });

    test('windows long text to its tail and says how much there is', () async {
      await testNocterm('preview tail', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(_details(content: [TextSection(_numbered(12))])),
        );

        final rows = _rows(tester);
        expect(rows[0], isEmpty);
        expect(rows[1], 'line 5');
        expect(rows[threadWindowRows], 'line 12');
        expect(rows[threadWindowRows + 1], '12 ${CardPreview.opens}');
        expect(screenText(tester), isNot(contains('line 4')));
        expect(
          _cellOf(tester, CardPreview.opens).style.color,
          appThemeDefault.textFaint,
        );
      });
    });

    test('inks accented text in its accent', () async {
      await testNocterm('preview accent', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              content: const [TextSection('boom', accent: DetailAccent.error)],
            ),
          ),
        );

        expect(
          _cellOf(tester, 'boom').style.color,
          DetailAccent.error.resolve(appThemeDefault),
        );
      });
    });

    test('lists links by title, or url when untitled', () async {
      await testNocterm('preview links', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              content: const [
                LinksSection([
                  DetailLink(url: 'https://a.example', title: 'A'),
                  DetailLink(url: 'https://b.example'),
                ]),
              ],
            ),
          ),
        );

        expect(_rows(tester).sublist(1, 3), ['A', 'https://b.example']);
      });
    });

    test('draws nothing for facts that lead the content', () async {
      await testNocterm('preview facts content', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              content: const [
                FactsSection([DetailFact('hidden', 'value')]),
              ],
            ),
          ),
        );

        expect(screenText(tester).trim(), isEmpty);
      });
    });

    test('names a created file and leaves its code closed', () async {
      await testNocterm('preview created', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              content: const [
                CreatedFileSection(
                  callId: 'tc1',
                  path: 'lib/new.dart',
                  lines: 3,
                  chars: 30,
                ),
              ],
            ),
            record: const ToolRecordReady('void main() {}\n'),
          ),
        );
        await tester.pump();

        final rows = _rows(tester);
        expect(rows[1], 'lib/new.dart  +3');
        expect(rows[2], isEmpty);
        expect(screenText(tester), isNot(contains('void main')));
      });
    });

    test('windows a diff to its head in a well', () async {
      await testNocterm('preview diff', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              content: const [
                DiffSection(
                  callId: 'tc1',
                  path: 'lib/a.dart',
                  lines: 12,
                  added: 6,
                  removed: 6,
                ),
              ],
            ),
            record: ToolRecordReady(_numbered(12)),
          ),
        );
        await tester.pump();

        final rows = _rows(tester);
        final first = rows.indexOf(' line 1');
        expect(first, greaterThan(0));
        expect(rows[first + threadWindowRows - 1], ' line 8');
        expect(rows[first + threadWindowRows], ' 12 ${CardPreview.opens}');
        expect(screenText(tester), isNot(contains('line 9')));
        expect(
          _cellOf(tester, 'line 1').style.backgroundColor,
          appThemeDefault.surfaceInspectorWell,
        );
      });
    });

    test('windows stored output to its tail in a well', () async {
      await testNocterm('preview stored', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              content: const [
                StoredOutputSection(
                  callId: 'tc1',
                  summary: 'all of it',
                  lines: 12,
                  chars: 90,
                ),
              ],
            ),
            record: ToolRecordReady(_numbered(12)),
          ),
        );
        await tester.pump();

        final rows = _rows(tester);
        expect(rows.indexOf(' line 5'), greaterThan(0));
        expect(screenText(tester), isNot(contains('line 4')));
        expect(screenText(tester), contains('12 ${CardPreview.opens}'));
        expect(
          _cellOf(tester, 'line 12').style.backgroundColor,
          appThemeDefault.surfaceInspectorWell,
        );
      });
    });

    test('windows a shell call to the last rows of its screen', () async {
      final screen = Screen(rows: 24, cols: 40, scrollbackBytes: 0);
      VtParser(sink: screen).advance(
        utf8.encode(
          [for (var line = 1; line <= 12; line++) 'row $line\r\n'].join(),
        ),
      );
      screen.snapshot();
      final surface = _MockSurface();
      when(() => surface.changes).thenAnswer((_) => const Stream.empty());
      when(() => surface.screen).thenReturn(screen);
      when(() => surface.exited).thenReturn(false);
      await testNocterm('preview shell', size: _size, (tester) async {
        await tester.pumpComponent(
          _preview(
            _details(
              content: const [TextSection('not this')],
              shellCallId: 'tc1',
            ),
            shell: ShellCallLive(surface),
          ),
        );
        await tester.pump();

        final rows = _rows(tester);
        expect(rows[0], isEmpty);
        expect(rows[1], 'row 6');
        expect(rows[threadWindowRows], isEmpty);
        expect(screenText(tester), isNot(contains('row 4')));
        expect(screenText(tester), isNot(contains('not this')));
      });
    });
  });
}
