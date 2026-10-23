import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

/// Records what reaches the content behind a modal.
class _Behind {
  int taps = 0;
  bool hovered = false;
}

Component _behind(_Behind behind) => Positioned.fill(
  child: Hoverable(
    onTap: () => behind.taps++,
    builder: (context, {required hovered}) {
      behind.hovered = hovered;
      return const SizedBox.expand();
    },
  ),
);

Component _card(void Function() onTap) => Center(
  child: GestureDetector(onTap: onTap, child: const Text('card')),
);

void main() {
  group('AppModalBarrier', () {
    test('dismisses on a click that misses its child, and keeps the click '
        'and the hover from what is behind it', () async {
      await testNocterm('barrier', size: const Size(20, 5), (tester) async {
        final behind = _Behind();
        var dismissals = 0;
        var cardTaps = 0;
        await tester.pumpComponent(
          Stack(
            children: [
              _behind(behind),
              Positioned.fill(
                child: AppModalBarrier(
                  onDismiss: () => dismissals++,
                  child: _card(() => cardTaps++),
                ),
              ),
            ],
          ),
        );

        await tester.hover(0, 0);
        await tester.tap(0, 0);
        expect(dismissals, 1);
        expect(behind.taps, 0);
        expect(behind.hovered, isFalse);

        await tester.tap(screenText(tester).indexOf('card'), 2);
        expect(cardTaps, 1);
        expect(dismissals, 1);
      });
    });

    test('paints its scrim behind the child', () async {
      await testNocterm('scrim', size: const Size(20, 5), (tester) async {
        final dim = appThemeDefault.surfaceChrome;
        await tester.pumpComponent(
          AppModalBarrier(dim: dim, child: _card(() {})),
        );
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.backgroundColor,
          dim,
        );
        expect(screenText(tester), contains('card'));
      });
    });
  });

  group('FullScreenModal', () {
    test('shows its child behind a barrier only while open', () async {
      await testNocterm('modal', size: const Size(20, 5), (tester) async {
        final behind = _Behind();
        var dismissals = 0;
        Component modal({required bool open}) => Stack(
          children: [
            _behind(behind),
            FullScreenModal(
              open: open,
              onDismiss: () => dismissals++,
              child: _card(() {}),
            ),
          ],
        );

        await tester.pumpComponent(modal(open: false));
        expect(screenText(tester), isNot(contains('card')));
        await tester.tap(0, 0);
        expect(behind.taps, 1);

        await tester.pumpComponent(modal(open: true));
        expect(screenText(tester), contains('card'));
        await tester.tap(0, 0);
        expect(dismissals, 1);
        expect(behind.taps, 1);
      });
    });
  });
}
