import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _size = Size(8, 1);

Component _rtl(Component child) =>
    Directionality(direction: TextDirection.rtl, child: child);

String _row(NoctermTester tester) =>
    tester.terminalState.getText().split('\n').first;

void main() {
  group('Directionality', () {
    test('reads left-to-right where no scope is above', () async {
      await testNocterm('no scope', size: _size, (tester) async {
        TextDirection? captured;
        await tester.pumpComponent(
          Builder(
            builder: (context) {
              captured = Directionality.of(context);
              return const SizedBox();
            },
          ),
        );
        expect(captured, TextDirection.ltr);
      });
    });

    test('notifies when the direction changes', () {
      const child = SizedBox();
      const ltr = Directionality(direction: TextDirection.ltr, child: child);
      const rtl = Directionality(direction: TextDirection.rtl, child: child);
      expect(ltr.updateShouldNotify(ltr), isFalse);
      expect(rtl.updateShouldNotify(ltr), isTrue);
    });
  });

  group('DirectionalInsets', () {
    test('start is left when reading left-to-right', () {
      const insets = DirectionalInsets(start: 1, top: 2, end: 3, bottom: 4);
      expect(
        insets.resolve(TextDirection.ltr),
        const EdgeInsets.only(left: 1, top: 2, right: 3, bottom: 4),
      );
    });

    test('start is right when reading right-to-left', () {
      const insets = DirectionalInsets(start: 1, top: 2, end: 3, bottom: 4);
      expect(
        insets.resolve(TextDirection.rtl),
        const EdgeInsets.only(left: 3, top: 2, right: 1, bottom: 4),
      );
    });

    test('symmetric insets compare by value', () {
      const insets = DirectionalInsets.symmetric(horizontal: 2, vertical: 1);
      expect(
        insets,
        const DirectionalInsets(start: 2, top: 1, end: 2, bottom: 1),
      );
      expect(
        insets.hashCode,
        const DirectionalInsets(start: 2, top: 1, end: 2, bottom: 1).hashCode,
      );
      expect(insets, isNot(const DirectionalInsets(start: 2)));
    });
  });

  group('DirectionalPadding', () {
    test('pads the start on the left by default', () async {
      await testNocterm('ltr padding', size: _size, (tester) async {
        await tester.pumpComponent(
          const DirectionalPadding(
            padding: DirectionalInsets(start: 2),
            child: Text('ab'),
          ),
        );
        expect(_row(tester), '  ab    ');
      });
    });

    test('pads the start on the right under a right-to-left scope', () async {
      await testNocterm('rtl padding', size: _size, (tester) async {
        await tester.pumpComponent(
          _rtl(
            const DirectionalPadding(
              padding: DirectionalInsets(start: 2),
              child: Align(alignment: Alignment.centerRight, child: Text('ab')),
            ),
          ),
        );
        expect(_row(tester), '    ab  ');
      });
    });
  });

  group('DirectionalPositioned', () {
    test('start is the left edge by default', () async {
      await testNocterm('ltr positioned', size: _size, (tester) async {
        await tester.pumpComponent(
          const Stack(
            children: [
              DirectionalPositioned(start: 1, child: Text('ab')),
            ],
          ),
        );
        expect(_row(tester), ' ab     ');
      });
    });

    test('start is the right edge under a right-to-left scope', () async {
      await testNocterm('rtl positioned', size: _size, (tester) async {
        await tester.pumpComponent(
          _rtl(
            const Stack(
              children: [
                DirectionalPositioned(start: 1, child: Text('ab')),
              ],
            ),
          ),
        );
        expect(_row(tester), '     ab ');
      });
    });
  });
}
