import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

import 'split_pane_harness.dart';

const int _terminalWidth = 80;

const double _narrowWidth = 30;

const double _defaultFraction = 2 / 3;

const int _minPaneWidth = 20;

const int _wideRightMinimum = 26;

final int _defaultBoundary = (_terminalWidth * _defaultFraction).round();
final int _narrowBoundary = (_narrowWidth / 2).round();

Component _split({Collapsed? collapsed}) => SplitHarness(
  left: const SizedBox.expand(child: Text('L')),
  right: const SizedBox.expand(child: Text('R')),
  fraction: _defaultFraction,
  collapsed: collapsed,
  minLeftWidth: _minPaneWidth,
  minRightWidth: _minPaneWidth,
);

Component _splitWithWideRight() => const SplitHarness(
  left: SizedBox.expand(child: Text('L')),
  right: SizedBox.expand(child: Text('R')),
  fraction: _defaultFraction,
  minLeftWidth: _minPaneWidth,
  minRightWidth: _wideRightMinimum,
);

Component _splitWithDefaults() => const SplitHarness(
  left: SizedBox.expand(child: Text('L')),
  right: SizedBox.expand(child: Text('R')),
);

int _boundaryIn(NoctermTester tester, int width) =>
    tester.terminalState.getTextAt(0, 0, length: width)!.indexOf('R');

int _boundaryOf(NoctermTester tester) =>
    tester.terminalState.getTextAt(0, 0, length: _terminalWidth)!.indexOf('R');

Future<void> _dragBoundaryTo(
  NoctermTester tester, {
  required int from,
  required int to,
}) async {
  await tester.press(from - 1, 0);
  await tester.sendMouseEvent(
    MouseEvent(
      button: MouseButton.left,
      x: to - 1,
      y: 0,
      pressed: true,
      isMotion: true,
    ),
  );
  await tester.release(to - 1, 0);
}

void main() {
  group('SplitPane', () {
    test('opens chat-first and drags between the two minimums', () async {
      final width = referenceM.width.toInt();
      final widest = width - workspaceMin;
      await testNocterm('default minimums', size: referenceM, (tester) async {
        await tester.pumpComponent(_splitWithDefaults());
        final opened = width - workspaceWidth(width);
        expect(_boundaryIn(tester, width), opened);

        await _dragBoundaryTo(tester, from: opened, to: 4);
        expect(_boundaryIn(tester, width), chatMin);

        await _dragBoundaryTo(tester, from: chatMin, to: width - 2);
        expect(_boundaryIn(tester, width), widest);
      });
    });

    test('reports the end of a drag after the boundary settles', () async {
      await testNocterm('split drag end', (tester) async {
        var ends = 0;
        await tester.pumpComponent(
          SplitHarness(
            left: const SizedBox.expand(child: Text('L')),
            right: const SizedBox.expand(child: Text('R')),
            fraction: _defaultFraction,
            onResizeEnd: () => ends++,
            minLeftWidth: _minPaneWidth,
            minRightWidth: _minPaneWidth,
          ),
        );

        await _dragBoundaryTo(tester, from: _defaultBoundary, to: 40);
        expect(_boundaryOf(tester), 40);
        expect(ends, 1);
      });
    });

    test('splits two to one by default', () async {
      await testNocterm('default split', (tester) async {
        await tester.pumpComponent(_split());

        expect(_boundaryOf(tester), _defaultBoundary);
      });
    });

    test('widens the left pane when dragged right', () async {
      await testNocterm('drag right', (tester) async {
        await tester.pumpComponent(_split());
        await _dragBoundaryTo(tester, from: _defaultBoundary, to: 60);

        expect(_boundaryOf(tester), 60);
      });
    });

    test('narrows the left pane when dragged left', () async {
      await testNocterm('drag left', (tester) async {
        await tester.pumpComponent(_split());
        await _dragBoundaryTo(tester, from: _defaultBoundary, to: 31);

        expect(_boundaryOf(tester), 31);
      });
    });

    test('holds the left pane at its minimum width', () async {
      await testNocterm('clamp left', (tester) async {
        await tester.pumpComponent(_split());
        await _dragBoundaryTo(tester, from: _defaultBoundary, to: 4);

        expect(_boundaryOf(tester), _minPaneWidth);
      });
    });

    test('holds the right pane at its minimum width', () async {
      await testNocterm('clamp right', (tester) async {
        await tester.pumpComponent(_split());
        await _dragBoundaryTo(tester, from: _defaultBoundary, to: 78);

        expect(_boundaryOf(tester), _terminalWidth - _minPaneWidth);
      });
    });

    test('holds the right pane at a wider minimum when given one', () async {
      await testNocterm('clamp wide right', (tester) async {
        await tester.pumpComponent(_splitWithWideRight());
        await _dragBoundaryTo(tester, from: _defaultBoundary, to: 78);

        expect(_boundaryOf(tester), _terminalWidth - _wideRightMinimum);
      });
    });

    test('hides the right pane while collapsed', () async {
      await testNocterm('collapse', (tester) async {
        await tester.pumpComponent(_split(collapsed: Collapsed(value: true)));

        expect(_boundaryOf(tester), -1);
      });
    });

    test('brings the right pane back at the width it left', () async {
      await testNocterm('expand', (tester) async {
        const dragged = 60;
        final collapsed = Collapsed(value: false);
        await tester.pumpComponent(_split(collapsed: collapsed));
        await _dragBoundaryTo(tester, from: _defaultBoundary, to: dragged);
        collapsed.value = true;
        await tester.pump();
        expect(_boundaryOf(tester), -1);

        collapsed.value = false;
        await tester.pump();
        expect(_boundaryOf(tester), dragged);
      });
    });

    test('cannot be resized while collapsed', () async {
      await testNocterm('collapsed drag', (tester) async {
        final collapsed = Collapsed(value: true);
        await tester.pumpComponent(_split(collapsed: collapsed));
        await _dragBoundaryTo(tester, from: _terminalWidth, to: 40);
        collapsed.value = false;
        await tester.pump();

        expect(_boundaryOf(tester), _defaultBoundary);
      });
    });

    test('clamps the left width of every split it is asked for', () {
      expect(SplitPane.leftWidth(total: 120, fraction: null), 65);
      expect(SplitPane.leftWidth(total: 120, fraction: 0.9), 72);
      expect(SplitPane.leftWidth(total: 120, fraction: 0.1), chatMin);
      expect(SplitPane.leftWidth(total: 30, fraction: null), 15);
    });

    test('splits evenly when neither pane can meet its minimum', () async {
      await testNocterm('narrow split', (tester) async {
        await tester.pumpComponent(_split());

        expect(_boundaryOf(tester), _narrowBoundary);
      }, size: const Size(_narrowWidth, 5));
    });
  });
}
