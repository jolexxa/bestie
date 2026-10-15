import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const Color _ink = Color(0xFF123456);
const Color _ruleInk = Color(0xFF654321);

const double _paneWidth = 30;

const Size _terminalSize = Size(80, 10);

/// Pins a markdown view to a fixed pane width beside empty space, the chat
/// pane's shape.
Component _paned(String data, {MarkdownTheme? theme}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    SizedBox(
      width: _paneWidth,
      child: MarkdownView(data, theme: theme),
    ),
    Expanded(child: const SizedBox()),
  ],
);

String? _rowText(NoctermTester tester, int y, {int length = 30}) =>
    tester.terminalState.getTextAt(0, y, length: length);

Color? _colorAt(NoctermTester tester, int x, int y) =>
    tester.terminalState.getCellAt(x, y)?.style.color;

void main() {
  group('heading rules', () {
    test('a Display heading rules the row below as wide as its text', () async {
      await testNocterm('display rule', (tester) async {
        await tester.pumpComponent(_paned('# Title'));
        expect(_rowText(tester, 0, length: 5), 'TITLE');
        expect(_rowText(tester, 1, length: 5), '━' * 5);
        expect(_rowText(tester, 1, length: 7)?.substring(5), '  ');
      }, size: _terminalSize);
    });

    test('a Section heading rules the row below with a single line', () async {
      await testNocterm('section rule', (tester) async {
        await tester.pumpComponent(_paned('## Section'));
        expect(_rowText(tester, 0, length: 7), 'Section');
        expect(_rowText(tester, 1, length: 7), '─' * 7);
        expect(_rowText(tester, 1, length: 9)?.substring(7), '  ');
      }, size: _terminalSize);
    });

    test('a rule takes the ink its theme names', () async {
      await testNocterm('rule ink', (tester) async {
        await tester.pumpComponent(
          _paned(
            '# Title',
            theme: const MarkdownTheme(
              paragraphStyle: TextStyle(color: _ink),
              h1RuleStyle: TextStyle(color: _ruleInk),
            ),
          ),
        );
        expect(_colorAt(tester, 0, 0), _ink);
        expect(_colorAt(tester, 0, 1), _ruleInk);
      }, size: _terminalSize);
    });

    test('a rule without an ink of its own takes the paragraph ink', () async {
      await testNocterm('inherited rule ink', (tester) async {
        await tester.pumpComponent(
          _paned(
            '# Title',
            theme: const MarkdownTheme(paragraphStyle: TextStyle(color: _ink)),
          ),
        );
        expect(_colorAt(tester, 0, 1), _ink);
      }, size: _terminalSize);
    });

    test('a rule with no ink anywhere takes the terminal default', () async {
      await testNocterm('default rule ink', (tester) async {
        await tester.pumpComponent(_paned('# Title'));
        expect(_colorAt(tester, 0, 1), Color.defaultColor);
      }, size: _terminalSize);
    });

    test('a heading owns the rows under it', () async {
      await testNocterm('heading rhythm', (tester) async {
        await tester.pumpComponent(
          _paned('intro\n\n# Title\n\nbody\n\n### Third\n\nmore'),
        );
        // A blank row before each heading, none after it.
        expect(_rowText(tester, 0, length: 5), 'intro');
        expect(_rowText(tester, 1, length: 5)?.trim(), '');
        expect(_rowText(tester, 2, length: 5), 'TITLE');
        expect(_rowText(tester, 3, length: 5), '━' * 5);
        expect(_rowText(tester, 4, length: 4), 'body');
        expect(_rowText(tester, 5, length: 5)?.trim(), '');
        expect(_rowText(tester, 6, length: 5), 'Third');
        expect(_rowText(tester, 7, length: 4), 'more');
      }, size: _terminalSize);
    });

    test('a drag across a ruled heading copies no rule', () async {
      await testNocterm('rule selection', (tester) async {
        String? copied;
        await tester.pumpComponent(
          SelectionArea(
            onSelectionCompleted: (text) => copied = text,
            child: _paned('# Title\n\nbody'),
          ),
        );
        await tester.press(0, 0);
        await tester.sendMouseEvent(
          const MouseEvent(
            button: MouseButton.left,
            x: 4,
            y: 2,
            pressed: true,
            isMotion: true,
          ),
        );
        await tester.release(4, 2);
        expect(copied, 'TITLE\nbody');
      }, size: _terminalSize);
    });
  });
}
