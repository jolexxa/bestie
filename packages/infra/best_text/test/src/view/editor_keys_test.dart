import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import '../../support/find_render.dart';

const _ctrl = ModifierKeys(ctrl: true);
const _shift = ModifierKeys(shift: true);
const _ctrlShift = ModifierKeys(ctrl: true, shift: true);

Future<void> _send(
  NoctermTester tester,
  LogicalKey key, [
  ModifierKeys modifiers = const ModifierKeys(),
]) => tester.sendKeyEvent(KeyboardEvent(logicalKey: key, modifiers: modifiers));

void main() {
  group('Editor keys', () {
    test('unbound shortcuts carrying text reach the host', () async {
      await testNocterm('host shortcuts', (tester) async {
        final controller = EditorController(text: '0.85');
        final shortcuts = <LogicalKey>[];
        await tester.pumpComponent(
          Focusable(
            focused: true,
            onKeyEvent: (event) {
              shortcuts.add(event.logicalKey);
              return true;
            },
            child: Editor(controller: controller, focused: true),
          ),
        );
        for (final key in [LogicalKey.keyO, LogicalKey.keyP]) {
          await _send(tester, key, _ctrl);
          await tester.sendKeyEvent(
            KeyboardEvent(
              logicalKey: key,
              character: key == LogicalKey.keyO ? 'o' : 'p',
              modifiers: _ctrl,
            ),
          );
        }
        expect(shortcuts, [
          LogicalKey.keyO,
          LogicalKey.keyO,
          LogicalKey.keyP,
          LogicalKey.keyP,
        ]);
        expect(controller.text, '0.85');
      });
    });

    test('Enter submits the text and completes editing', () async {
      await testNocterm('enter submits', (tester) async {
        final controller = EditorController(text: 'hi');
        final submitted = <String>[];
        var completed = 0;
        await tester.pumpComponent(
          Editor(
            controller: controller,
            focused: true,
            onEditingComplete: () => completed++,
            onSubmitted: submitted.add,
          ),
        );
        await tester.sendEnter();
        expect(submitted, ['hi']);
        expect(completed, 1);
        expect(controller.text, 'hi');
      });
    });

    test('Shift+Enter inserts a newline in a multiline editor', () async {
      await testNocterm('shift enter', (tester) async {
        final controller = EditorController(text: 'a');
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, maxLines: 3),
        );
        await _send(tester, LogicalKey.enter, _shift);
        expect(controller.text, 'a\n');
      });
    });

    test('Backspace and Delete remove one grapheme', () async {
      await testNocterm('backspace delete', (tester) async {
        final controller = EditorController(text: 'abc')
          ..selection = Selection.cursor(1);
        await tester.pumpComponent(
          Editor(controller: controller, focused: true),
        );
        await tester.sendDelete();
        expect(controller.text, 'ac');
        await tester.sendBackspace();
        expect(controller.text, 'c');
      });
    });

    test('Page keys move a viewport at a time, keeping the column', () async {
      await testNocterm('page keys', (tester) async {
        final lines = List.generate(10, (index) => 'line $index');
        final controller = EditorController(text: lines.join('\n'))
          ..selection = Selection.cursor(2);
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, maxLines: 4),
        );
        await _send(tester, LogicalKey.pageDown);
        expect(
          controller.selection,
          Selection.cursor('line 0\n'.length * 4 + 2),
        );
        await _send(tester, LogicalKey.pageUp, _shift);
        expect(controller.selection.main.anchor, 'line 0\n'.length * 4 + 2);
        expect(controller.selection.main.head, 2);
      });
    });

    test('Ctrl+Home and Ctrl+End jump to the ends of the text', () async {
      await testNocterm('document edges', (tester) async {
        final controller = EditorController(text: 'ab\ncd')
          ..selection = Selection.cursor(1);
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, maxLines: 2),
        );
        await _send(tester, LogicalKey.end, _ctrl);
        expect(controller.selection, Selection.cursor(5));
        await _send(tester, LogicalKey.home, _ctrlShift);
        expect(
          controller.selection,
          Selection.single(const SelectionRange(anchor: 5, head: 0)),
        );
      });
    });

    test('Ctrl+T transposes, Ctrl+Z undoes and Ctrl+Y redoes', () async {
      await testNocterm('transpose undo redo', (tester) async {
        final controller = EditorController(text: 'ab');
        await tester.pumpComponent(
          Editor(controller: controller, focused: true),
        );
        await _send(tester, LogicalKey.keyT, _ctrl);
        expect(controller.text, 'ba');
        await _send(tester, LogicalKey.keyZ, _ctrl);
        expect(controller.text, 'ab');
        await _send(tester, LogicalKey.keyY, _ctrl);
        expect(controller.text, 'ba');
      });
    });

    test('Tab indents and Shift+Tab outdents under an indent policy', () async {
      await testNocterm('indent keys', (tester) async {
        final controller = EditorController(text: 'a')
          ..selection = Selection.cursor(0);
        await tester.pumpComponent(
          Editor(
            controller: controller,
            focused: true,
            maxLines: 2,
            indent: const IndentPolicy(unit: '  '),
          ),
        );
        await tester.sendTab();
        expect(controller.text, '  a');
        await _send(tester, LogicalKey.tab, _shift);
        expect(controller.text, 'a');
      });
    });

    test('a read-only editor moves but never edits or undoes', () async {
      await testNocterm('read only', (tester) async {
        final controller = EditorController(text: 'ab')
          ..apply(
            ChangeSet.of(const [Change.insert(2, 'c')], 2),
            actor: Actor.user,
            kind: EditKind.typing,
          );
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, readOnly: true),
        );
        await tester.enterText('x');
        await tester.sendBackspace();
        await _send(tester, LogicalKey.keyZ, _ctrl);
        await tester.paste('y');
        expect(controller.text, 'abc');
        await tester.sendArrowLeft();
        expect(controller.selection, Selection.cursor(2));
      });
    });

    test('a disabled editor ignores keys', () async {
      await testNocterm('disabled', (tester) async {
        final controller = EditorController(text: 'ab');
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, enabled: false),
        );
        await tester.sendArrowLeft();
        await tester.enterText('x');
        expect(controller.text, 'ab');
        expect(controller.selection, Selection.cursor(2));
      });
    });

    test('a rebuild picks up new controllers and a focus change', () async {
      await testNocterm('rebuilt props', (tester) async {
        final first = EditorController(text: 'first');
        final second = EditorController(text: 'second');
        final scroll = ScrollController();
        final props = _Props(controller: first);
        await tester.pumpComponent(_Host(props));
        props.update(controller: second, scroll: scroll);
        await tester.pump();
        expect(findRenderEditor().map.text, 'second');
        await tester.enterText('!');
        expect(second.text, 'second!');
        expect(first.text, 'first');
        expect(identical(findRenderEditor().scroll, scroll), isTrue);
        props.update(focused: false);
        await tester.pump();
        expect(tester.terminalState.getCellAt(7, 0)!.style.reverse, isFalse);
        props.update(controller: null, scroll: null);
        await tester.pump();
        expect(findRenderEditor().map.text, '');
        await tester.enterText('?');
        expect(second.text, 'second!');
        expect(identical(findRenderEditor().scroll, scroll), isFalse);
      });
    });

    test('a triple click selects the paragraph', () async {
      await testNocterm('triple click', (tester) async {
        final controller = EditorController(text: 'one two\nthree');
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, maxLines: 2),
        );
        for (var click = 0; click < 3; click++) {
          await tester.press(1, 0);
          await tester.release(1, 0);
        }
        expect(controller.selection.main.start, 0);
        expect(controller.selection.main.end, 7);
      });
    });
  });
}

/// Editor props a host rebuilds with.
final class _Props extends ChangeNotifier {
  _Props({required this.controller});

  EditorController? controller;
  ScrollController? scroll;
  bool focused = true;

  void update({
    Object? controller = _unset,
    Object? scroll = _unset,
    bool? focused,
  }) {
    if (controller != _unset) this.controller = controller as EditorController?;
    if (scroll != _unset) this.scroll = scroll as ScrollController?;
    this.focused = focused ?? this.focused;
    notifyListeners();
  }

  static const _unset = Object();
}

class _Host extends StatefulComponent {
  const _Host(this.props);

  final _Props props;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  void initState() {
    super.initState();
    component.props.addListener(_changed);
  }

  @override
  void dispose() {
    component.props.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Component build(BuildContext context) => Editor(
    controller: component.props.controller,
    scrollController: component.props.scroll,
    focused: component.props.focused,
    maxLines: 2,
  );
}
