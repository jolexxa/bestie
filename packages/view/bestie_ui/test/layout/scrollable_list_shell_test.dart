import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

class _Harness extends StatefulComponent {
  const _Harness({required this.controller, required this.completed});

  final ScrollController controller;
  final List<String> completed;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  double width = 40;
  int revision = 0;
  int builds = 0;

  void refresh() => setState(() => revision++);
  void resize() => setState(() => width = 24);

  @override
  Component build(BuildContext context) => AppTheme(
    data: appThemeDefault,
    child: TuiTheme(
      data: appThemeDefault.tui,
      child: Row(
        children: [
          SizedBox(
            width: width,
            child: ScrollableListShell(
              controller: component.controller,
              lazy: true,
              cacheExtent: 2,
              itemCount: 1000,
              enableSelection: true,
              onSelectionCompleted: component.completed.add,
              itemBuilder: (_, index) {
                builds++;
                return Text('message-$index version-$revision');
              },
            ),
          ),
          Expanded(child: const SizedBox()),
        ],
      ),
    ),
  );
}

void main() {
  test('updates visible messages without building the whole history', () {
    return testNocterm('lazy updates', size: const Size(80, 10), (
      tester,
    ) async {
      final controller = ScrollController();
      final completed = <String>[];
      await tester.pumpComponent(
        _Harness(controller: controller, completed: completed),
      );
      final state = tester.findState<_HarnessState>();
      expect(state.builds, lessThan(20));

      state
        ..builds = 0
        ..refresh();
      await tester.pump();
      expect(state.builds, lessThan(20));
      expect(tester.terminalState, containsText('message-0 version-1'));
      expect(tester.terminalState, isNot(containsText('message-999')));
      controller.dispose();
    });
  });

  test('copies a selection retained offscreen across a pane resize', () {
    return testNocterm('lazy selection', size: const Size(80, 10), (
      tester,
    ) async {
      final controller = ScrollController();
      final completed = <String>[];
      await tester.pumpComponent(
        _Harness(controller: controller, completed: completed),
      );
      await tester.press(0, 2);
      await tester.sendMouseEvent(
        const MouseEvent(
          button: MouseButton.left,
          x: 9,
          y: 4,
          pressed: true,
          isMotion: true,
          buttons: {MouseButton.left},
        ),
      );

      controller.jumpTo(100);
      await tester.pump();
      tester.findState<_HarnessState>().resize();
      await tester.pump();
      await tester.release(9, 4);

      expect(completed, [
        'message-2 version-0\nmessage-3 version-0\nmessage-4',
      ]);
      controller.dispose();
    });
  });

  test('copies every message traversed by a scrolling drag', () {
    return testNocterm('scrolling selection', size: const Size(80, 10), (
      tester,
    ) async {
      final controller = ScrollController();
      final completed = <String>[];
      await tester.pumpComponent(
        _Harness(controller: controller, completed: completed),
      );
      await tester.press(0, 2);
      for (final offset in [4, 8, 12, 16]) {
        controller.jumpTo(offset.toDouble());
        await tester.pump();
        await tester.sendMouseEvent(
          const MouseEvent(
            button: MouseButton.left,
            x: 10,
            y: 4,
            pressed: true,
            isMotion: true,
            buttons: {MouseButton.left},
          ),
        );
      }
      await tester.release(10, 4);

      expect(completed, [
        [
          for (var index = 2; index < 20; index++) 'message-$index version-0',
          'message-20',
        ].join('\n'),
      ]);
      controller.dispose();
    });
  });
}
