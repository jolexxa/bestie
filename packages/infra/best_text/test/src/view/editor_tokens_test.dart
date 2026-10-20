import 'dart:async';

import 'package:best_text/best_text.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:pl_detection/pl_detection.dart';
import 'package:test/test.dart';
import 'package:val_highlight/languages/all.dart';

class _MockResolver extends Mock implements Resolver {}

const at = Sigil('@');
const shift = ModifierKeys(shift: true);
const theme = EditorTheme(
  highlight: {'keyword': TextStyle(color: Colors.magenta)},
  chip: TextStyle(backgroundColor: Colors.blue),
  draft: TextStyle(color: Colors.gray),
);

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

/// Settles pending resolver answers and repaints.
Future<void> _settle(NoctermTester tester) async {
  await tester.pump();
  await Future<void>.delayed(Duration.zero);
  await tester.pump();
}

Color? _backgroundAt(NoctermTester tester, int column, [int row = 0]) =>
    tester.terminalState.getCellAt(column, row)?.style.backgroundColor;

Color? _colorAt(NoctermTester tester, int column, [int row = 0]) =>
    tester.terminalState.getCellAt(column, row)?.style.color;

void main() {
  late _MockResolver resolver;

  setUp(() {
    resolver = _MockResolver();
    when(() => resolver.sigil).thenReturn(at);
    when(
      () => resolver.resolve(any()),
    ).thenAnswer((_) async => const Unknown());
    when(
      () => resolver.resolve('real'),
    ).thenAnswer((_) async => const Resolved());
    when(() => resolver.suggest(any())).thenAnswer((_) async => const []);
  });

  Editor editor(
    EditorController controller, {
    List<Resolver>? resolvers,
    bool focused = true,
  }) => Editor(
    controller: controller,
    focused: focused,
    width: 30,
    resolvers: resolvers ?? [resolver],
    theme: theme,
    showCursor: false,
  );

  group('Editor tokens', () {
    test(
      'a resolved token paints as a chip and an unknown one stays plain',
      () async {
        await testNocterm('chip', (tester) async {
          final controller = EditorController(text: '@real @fake');
          await tester.pumpComponent(editor(controller));
          await _settle(tester);
          expect(
            tester.terminalState.getTextAt(0, 0, length: 12),
            ' real  @fake',
          );
          expect(_backgroundAt(tester, 0), Colors.blue);
          expect(_backgroundAt(tester, 5), Colors.blue);
          expect(_backgroundAt(tester, 6), isNot(Colors.blue));
          expect(_backgroundAt(tester, 7), isNot(Colors.blue));
        });
      },
    );

    test('a chip is one unit for motion, selection and clicks', () async {
      await testNocterm('atomic', (tester) async {
        final controller = EditorController(text: 'a @real b');
        await tester.pumpComponent(editor(controller));
        await _settle(tester);
        controller.selection = Selection.cursor(2);
        await tester.pump();
        await _key(tester, LogicalKey.arrowRight);
        expect(controller.selection, Selection.cursor(7));
        await _key(tester, LogicalKey.arrowLeft, shift);
        expect(
          controller.selection.main,
          const SelectionRange(anchor: 7, head: 2),
        );
        await tester.sendMouseEvent(
          const MouseEvent(button: MouseButton.left, x: 5, y: 0, pressed: true),
        );
        await tester.sendMouseEvent(
          const MouseEvent(
            button: MouseButton.left,
            x: 5,
            y: 0,
            pressed: false,
          ),
        );
        expect(controller.selection, Selection.cursor(7));
      });
    });

    test(
      'backspace at a chip end unfurls it to a draft, then edits text',
      () async {
        await testNocterm('unfurl', (tester) async {
          final controller = EditorController(text: '@real');
          await tester.pumpComponent(editor(controller));
          await _settle(tester);
          await _key(tester, LogicalKey.backspace);
          expect(controller.text, '@real');
          expect(_colorAt(tester, 1), Colors.gray);
          expect(_backgroundAt(tester, 1), isNot(Colors.blue));
          await _key(tester, LogicalKey.backspace);
          expect(controller.text, '@rea');
          expect(_colorAt(tester, 1), Colors.gray);
        });
      },
    );

    test('delete at a chip start unfurls it', () async {
      await testNocterm('unfurl forward', (tester) async {
        final controller = EditorController(text: '@real x')
          ..selection = Selection.cursor(0);
        await tester.pumpComponent(editor(controller));
        await _settle(tester);
        await _key(tester, LogicalKey.delete);
        expect(controller.text, '@real x');
        expect(_colorAt(tester, 0), Colors.gray);
        await _key(tester, LogicalKey.delete);
        expect(controller.text, 'real x');
      });
    });

    test('typing a token drafts it and leaving it lets it resolve', () async {
      await testNocterm('draft', (tester) async {
        final controller = EditorController(text: '');
        await tester.pumpComponent(editor(controller));
        await _type(tester, '@rea');
        expect(_colorAt(tester, 0), Colors.gray);
        await _type(tester, 'l');
        await _settle(tester);
        expect(_colorAt(tester, 0), Colors.gray);
        await _type(tester, ' ');
        await _settle(tester);
        expect(_backgroundAt(tester, 0), Colors.blue);
        expect(controller.text, '@real ');
      });
    });

    test('tab accepts the draft and the cursor leaving it clears it', () async {
      await testNocterm('accept', (tester) async {
        final controller = EditorController(text: 'x');
        await tester.pumpComponent(editor(controller));
        await _type(tester, ' @real');
        await _settle(tester);
        expect(_colorAt(tester, 2), Colors.gray);
        await _key(tester, LogicalKey.tab);
        await tester.pump();
        expect(_backgroundAt(tester, 2), Colors.blue);
        expect(controller.text, 'x @real');
        await _key(tester, LogicalKey.backspace);
        expect(_colorAt(tester, 2), Colors.gray);
        await _key(tester, LogicalKey.home);
        await _key(tester, LogicalKey.end);
        expect(_backgroundAt(tester, 2), Colors.blue);
      });
    });

    test('shift+tab leaves a draft alone', () async {
      await testNocterm('shift tab', (tester) async {
        final controller = EditorController(text: 'x');
        await tester.pumpComponent(editor(controller));
        await _type(tester, ' @re');
        await _key(tester, LogicalKey.tab, shift);
        expect(controller.text, 'x @re');
        expect(_colorAt(tester, 2), Colors.gray);
      });
    });

    test('a selection across a chip takes it whole and deletes it', () async {
      await testNocterm('select across', (tester) async {
        final controller = EditorController(text: 'ab @real cd')
          ..selection = Selection.cursor(1);
        await tester.pumpComponent(editor(controller));
        await _settle(tester);
        for (var step = 0; step < 4; step++) {
          await _key(tester, LogicalKey.arrowRight, shift);
        }
        expect(
          controller.selection.main,
          const SelectionRange(anchor: 1, head: 9),
        );
        await _key(tester, LogicalKey.backspace);
        expect(controller.text, 'acd');
      });
    });

    test('new resolvers re-tokenize and obscured text has no tokens', () async {
      await testNocterm('resolvers', (tester) async {
        final controller = EditorController(text: '@real');
        await tester.pumpComponent(editor(controller));
        await _settle(tester);
        expect(_backgroundAt(tester, 0), Colors.blue);
        await tester.pumpComponent(editor(controller, resolvers: const []));
        expect(_backgroundAt(tester, 0), isNot(Colors.blue));
        await tester.pumpComponent(
          Editor(
            controller: controller,
            focused: true,
            width: 30,
            obscureText: true,
            resolvers: [resolver],
            theme: theme,
          ),
        );
        await _settle(tester);
        expect(_backgroundAt(tester, 0), isNot(Colors.blue));
        await _key(tester, LogicalKey.arrowLeft);
        expect(controller.selection, Selection.cursor(4));
      });
    });

    test('read-only editors never unfurl', () async {
      await testNocterm('read only', (tester) async {
        final controller = EditorController(text: '@real');
        await tester.pumpComponent(
          Editor(
            controller: controller,
            focused: true,
            width: 30,
            readOnly: true,
            resolvers: [resolver],
            theme: theme,
          ),
        );
        await _settle(tester);
        await _key(tester, LogicalKey.backspace);
        expect(_backgroundAt(tester, 0), Colors.blue);
      });
    });
  });

  group('Editor highlighting', () {
    test('paints the grammar and switches when it changes', () async {
      await testNocterm('grammar', (tester) async {
        final controller = EditorController(text: 'final x = 1;');
        await tester.pumpComponent(
          Editor(
            controller: controller,
            width: 30,
            grammar: dartLanguage,
            theme: theme,
          ),
        );
        expect(_colorAt(tester, 0), Colors.magenta);
        await tester.pumpComponent(
          Editor(
            controller: controller,
            width: 30,
            grammar: jsonLanguage,
            theme: theme,
          ),
        );
        expect(_colorAt(tester, 0), isNot(Colors.magenta));
        await tester.pumpComponent(
          Editor(controller: controller, width: 30, theme: theme),
        );
        expect(_colorAt(tester, 0), isNot(Colors.magenta));
      });
    });

    test(
      'a pasted island is detected and coloured with its own grammar',
      () async {
        await testNocterm('paste region', (tester) async {
          final controller = EditorController(text: 'see:\n');
          await tester.pumpComponent(
            Editor(
              controller: controller,
              focused: true,
              width: 40,
              maxLines: 10,
              grammar: markdownLanguage,
              languages: allLanguagesRegistry(),
              detector: Detector(detectableLanguages),
              theme: theme,
            ),
          );
          await tester.paste(
            'package main\n\nimport "fmt"\n\n'
            'func main() {\n\tfmt.Println("hi")\n}\n',
          );
          expect(_colorAt(tester, 0, 1), Colors.magenta);
          expect(_colorAt(tester, 0), isNot(Colors.magenta));
          await _key(tester, LogicalKey.home, const ModifierKeys(ctrl: true));
          await _type(tester, 'x');
          expect(_colorAt(tester, 1, 1), Colors.magenta);
          controller.text = 'reloaded';
          await tester.pump();
          expect(_colorAt(tester, 0), isNot(Colors.magenta));
        });
      },
    );

    test('prose pasted into a markdown editor opens no island', () async {
      await testNocterm('paste prose', (tester) async {
        final controller = EditorController(text: '');
        await tester.pumpComponent(
          Editor(
            controller: controller,
            focused: true,
            width: 40,
            maxLines: 4,
            maxLength: 3,
            grammar: markdownLanguage,
            detector: Detector(detectableLanguages),
            theme: theme,
          ),
        );
        await tester.paste('hello there friend\n');
        expect(controller.text, '');
      });
    });
  });
}
