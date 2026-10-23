import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _list(ScrollController controller, {int count = 40, int tall = 0}) =>
    ListView.builder(
      controller: controller,
      itemCount: count,
      itemBuilder: (_, index) => SizedBox(
        height: index == 0 && tall > 0 ? tall.toDouble() : 1,
        child: Text('item $index'),
      ),
    );

void main() {
  group('PageMove.landing', () {
    test('is the row a step or a snap lands on, and nothing to scroll', () {
      expect(const StepTo(4).landing, 4);
      expect(const SnapToEdge(7).landing, 7);
      expect(const ScrollPage().landing, isNull);
      expect(const NoMove().landing, isNull);
    });
  });

  group('pageMove', () {
    test('steps onto a neighbor that starts on screen', () {
      return testNocterm('step', size: const Size(20, 8), (tester) async {
        final controller = ViewportListScrollController();
        addTearDown(controller.dispose);
        await tester.pumpComponent(_list(controller));

        // Viewport covers rows 32..39.
        expect(
          controller.pageMove(selected: 35, count: 40, up: true),
          isA<StepTo>().having((move) => move.index, 'index', 34),
        );
        expect(
          controller.pageMove(selected: 35, count: 40, up: false),
          isA<StepTo>().having((move) => move.index, 'index', 36),
        );
      });
    });

    test('scrolls when the neighbor is off screen or missing', () {
      return testNocterm('scroll', size: const Size(20, 8), (tester) async {
        final controller = ViewportListScrollController();
        addTearDown(controller.dispose);
        await tester.pumpComponent(_list(controller));

        expect(
          controller.pageMove(selected: 32, count: 40, up: true),
          const ScrollPage(),
        );
        expect(
          controller.pageMove(selected: 39, count: 40, up: false),
          const ScrollPage(),
        );
      });
    });

    test('snaps a selection that drifted off screen to the edge', () {
      return testNocterm('snap', size: const Size(20, 8), (tester) async {
        final controller = ViewportListScrollController();
        addTearDown(controller.dispose);
        await tester.pumpComponent(_list(controller));

        expect(
          controller.pageMove(selected: 3, count: 40, up: true),
          isA<SnapToEdge>().having((move) => move.index, 'index', 32),
        );
        expect(
          controller.pageMove(selected: 3, count: 40, up: false),
          isA<SnapToEdge>().having((move) => move.index, 'index', 39),
        );
      });
    });

    test('has nowhere to go in an empty list', () {
      return testNocterm('empty', size: const Size(20, 8), (tester) async {
        final controller = ViewportListScrollController();
        addTearDown(controller.dispose);
        await tester.pumpComponent(_list(controller, count: 0));

        expect(
          controller.pageMove(selected: 0, count: 0, up: true),
          const NoMove(),
        );
      });
    });

    test('scrolls through an item taller than the viewport', () {
      return testNocterm('tall', size: const Size(20, 8), (tester) async {
        final controller = ViewportListScrollController();
        addTearDown(controller.dispose);
        await tester.pumpComponent(_list(controller, count: 2, tall: 12));

        // Viewport covers rows 5..12: the tall item's tail and the short item.
        expect(
          controller.pageMove(selected: 1, count: 2, up: true),
          const ScrollPage(),
        );
      });
    });
  });
}
