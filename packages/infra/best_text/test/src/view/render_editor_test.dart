import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import '../../support/find_render.dart';

MouseEvent _wheel(MouseButton button) =>
    MouseEvent(button: button, x: 1, y: 1, pressed: true);

void main() {
  group('RenderEditor', () {
    test('the wheel scrolls a multiline editor three rows at a time', () async {
      await testNocterm('wheel', (tester) async {
        final lines = List.generate(12, (index) => 'line $index');
        final controller = EditorController(text: lines.join('\n'))
          ..selection = Selection.cursor(0);
        await tester.pumpComponent(
          Editor(controller: controller, focused: true, maxLines: 4),
        );
        final render = findRenderEditor();
        await tester.sendMouseEvent(_wheel(MouseButton.wheelDown));
        expect(render.firstRow, 3);
        await tester.sendMouseEvent(_wheel(MouseButton.wheelUp));
        expect(render.firstRow, 0);
        expect(render.handleMouseWheel(_wheel(MouseButton.middle)), isFalse);
      });
    });

    test(
      'the scroll controller reports rows, so a scrollbar can wrap it',
      () async {
        await testNocterm('scroll metrics', (tester) async {
          final scroll = ScrollController();
          final lines = List.generate(10, (index) => 'line $index');
          final controller = EditorController(text: lines.join('\n'));
          await tester.pumpComponent(
            Editor(
              controller: controller,
              focused: true,
              maxLines: 4,
              scrollController: scroll,
            ),
          );
          expect(scroll.viewportDimension, 4);
          expect(scroll.maxScrollExtent, 6);
          expect(scroll.offset, 6);
          controller.text = 'short';
          await tester.pump();
          expect(scroll.maxScrollExtent, 0);
          expect(scroll.offset, 0);
        });
      },
    );

    test('a multiline editor in a one-row box wraps and scrolls', () async {
      await testNocterm('one-row box', (tester) async {
        final lines = List.generate(6, (index) => 'line $index');
        final controller = EditorController(text: lines.join('\n'))
          ..selection = Selection.cursor(0);
        await tester.pumpComponent(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 1,
              width: 20,
              child: Editor(
                controller: controller,
                focused: true,
                maxLines: null,
              ),
            ),
          ),
        );
        final render = findRenderEditor();
        expect(render.viewportRows, 1);
        expect(tester.terminalState, containsText('line 0'));
        await tester.sendMouseEvent(
          const MouseEvent(
            button: MouseButton.wheelDown,
            x: 1,
            y: 0,
            pressed: true,
          ),
        );
        expect(render.firstRow, 3);
        expect(tester.terminalState, containsText('line 3'));
        expect(tester.cursor, isNull);
      });
    });

    test('the wheel leaves a single-line editor alone', () async {
      await testNocterm('wheel single line', (tester) async {
        await tester.pumpComponent(
          Editor(controller: EditorController(text: 'a'), focused: true),
        );
        final render = findRenderEditor();
        expect(render.handleMouseWheel(_wheel(MouseButton.wheelDown)), isFalse);
        expect(render.firstRow, 0);
      });
    });

    test('a single-line editor scrolls by column to show the cursor', () async {
      await testNocterm('column scroll', (tester) async {
        final controller = EditorController(text: 'abcdefghij');
        await tester.pumpComponent(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 5,
              child: Editor(controller: controller, focused: true),
            ),
          ),
        );
        final render = findRenderEditor();
        expect(render.firstColumn, 7);
        controller.selection = Selection.cursor(2);
        await tester.pump();
        expect(render.firstColumn, 2);
        expect(tester.terminalState.getTextAt(0, 0, length: 5), 'cdef ');
      });
    });

    test('a cancelled gesture ends the drag without selecting', () async {
      await testNocterm('cancelled gesture', (tester) async {
        final controller = EditorController(text: 'hello world');
        await tester.pumpComponent(
          Editor(controller: controller, focused: true),
        );
        final render = findRenderEditor();
        await tester.press(0, 0);
        render.annotation.onGesture!(
          const GestureCancelled(anchor: Offset.zero, position: Offset(3, 0)),
        );
        await tester.release(3, 0);
        expect(controller.selection, Selection.cursor(0));
      });
    });

    test('leaving the tree detaches the mouse annotation', () async {
      await testNocterm('detach', (tester) async {
        final shown = _Shown();
        await tester.pumpComponent(_Toggle(shown));
        final render = findRenderEditor();
        expect(render.annotation.validForMouseTracker, isTrue);
        shown.hide();
        await tester.pump();
        expect(render.annotation.validForMouseTracker, isFalse);
      });
    });
  });
}

/// Whether the editor is in the tree.
final class _Shown extends ChangeNotifier {
  bool editor = true;

  void hide() {
    editor = false;
    notifyListeners();
  }
}

class _Toggle extends StatefulComponent {
  const _Toggle(this.shown);

  final _Shown shown;

  @override
  State<_Toggle> createState() => _ToggleState();
}

class _ToggleState extends State<_Toggle> {
  @override
  void initState() {
    super.initState();
    component.shown.addListener(_changed);
  }

  @override
  void dispose() {
    component.shown.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Component build(BuildContext context) => Column(
    children: [
      if (component.shown.editor)
        Editor(controller: EditorController(text: 'a'), focused: true),
      const Text('below'),
    ],
  );
}
