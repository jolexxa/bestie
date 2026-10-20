import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const resolver = MapResolver(Sigil('@'), {
  'readme.md': 'README',
  'recipes/': 'recipes',
  'src/main.dart': 'main',
  'ra': 'ra',
  'rb': 'rb',
  'rc': 'rc',
  'rd': 'rd',
  're': 're',
});

Future<void> _key(
  NoctermTester tester,
  LogicalKey key, [
  ModifierKeys modifiers = const ModifierKeys(),
]) => tester.sendKeyEvent(KeyboardEvent(logicalKey: key, modifiers: modifiers));

Future<void> _type(NoctermTester tester, String text) async {
  for (final character in text.split('')) {
    await tester.sendKeyEvent(
      KeyboardEvent(logicalKey: LogicalKey.keyA, character: character),
    );
  }
}

/// Lets the debounce fire, the resolver answer and the popup paint.
Future<void> _settle(NoctermTester tester) async {
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 20));
  await tester.pump();
  await Future<void>.delayed(Duration.zero);
  await tester.pump();
}

Component _host(EditorController controller, {bool decorated = false}) =>
    Column(
      children: [
        Expanded(child: const SizedBox()),
        Editor(
          controller: controller,
          focused: true,
          maxLines: 2,
          showCursor: false,
          resolvers: const [resolver],
          decoration: decorated
              ? EditorDecoration(border: BoxBorder.all())
              : null,
          suggestDebounce: const Duration(milliseconds: 5),
          theme: const EditorTheme(
            chip: TextStyle(backgroundColor: Colors.blue),
          ),
        ),
      ],
    );

void main() {
  group('Editor popup', () {
    test('opens above the draft token and accepts with a space', () async {
      await testNocterm('popup accept', (tester) async {
        final controller = EditorController();
        await tester.pumpComponent(_host(controller));
        await _type(tester, 'see @re');
        await _settle(tester);
        final screen = tester.terminalState.getText();
        expect(screen, contains('README'));
        expect(screen, contains('recipes'));
        final rows = screen.split('\n');
        expect(rows[23], startsWith('see @re'));
        expect(rows[18].indexOf('┌'), 4);
        expect(tester.terminalState.getCellAt(6, 19)?.style.reverse, isTrue);
        await _key(tester, LogicalKey.arrowDown);
        expect(tester.terminalState.getCellAt(6, 20)?.style.reverse, isTrue);
        await _key(tester, LogicalKey.enter);
        expect(controller.text, 'see @recipes/ ');
        await _settle(tester);
        expect(tester.terminalState.getText(), isNot(contains('README')));
        expect(
          tester.terminalState.getCellAt(4, 23)?.style.backgroundColor,
          Colors.blue,
        );
      });
    });

    test('escape closes only the popup and typing reopens it', () async {
      await testNocterm('popup escape', (tester) async {
        final controller = EditorController();
        await tester.pumpComponent(_host(controller));
        await _type(tester, '@r');
        await _settle(tester);
        expect(tester.terminalState.getText(), contains('README'));
        await _key(tester, LogicalKey.escape);
        expect(tester.terminalState.getText(), isNot(contains('README')));
        expect(controller.text, '@r');
        await _type(tester, 'e');
        await _settle(tester);
        expect(tester.terminalState.getText(), contains('recipes'));
        await _key(tester, LogicalKey.arrowUp);
        await _key(tester, LogicalKey.tab);
        expect(controller.text, '@re ');
      });
    });

    test('shows a window of rows that follows the highlight', () async {
      await testNocterm('popup window', (tester) async {
        final controller = EditorController();
        await tester.pumpComponent(_host(controller, decorated: true));
        await _type(tester, '@r');
        await _settle(tester);
        var screen = tester.terminalState.getText();
        expect(screen, contains('README'));
        expect(screen, isNot(contains(' re ')));
        expect(screen.split('\n')[12].indexOf('┌'), 1);
        for (var step = 0; step < 6; step++) {
          await _key(tester, LogicalKey.arrowDown);
        }
        screen = tester.terminalState.getText();
        expect(screen, contains(' re '));
        expect(screen, isNot(contains('README')));
        expect(tester.terminalState.getCellAt(3, 18)?.style.reverse, isTrue);
      });
    });

    test('a query with no suggestions opens nothing', () async {
      await testNocterm('popup empty', (tester) async {
        final controller = EditorController();
        await tester.pumpComponent(_host(controller));
        await _type(tester, '@zz');
        await _settle(tester);
        expect(tester.terminalState.getText().trim(), '@zz');
        await _key(tester, LogicalKey.arrowUp);
        expect(controller.selection, Selection.cursor(3));
      });
    });
  });
}
