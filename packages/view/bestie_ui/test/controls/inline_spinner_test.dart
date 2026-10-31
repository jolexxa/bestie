import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _themed(Component child) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(data: appThemeDefault.tui, child: child),
);

class _Stillness extends ValueListenable<bool> {
  final List<VoidCallback> _listeners = [];
  bool _still = true;

  @override
  bool get value => _still;

  set value(bool still) {
    _still = still;
    for (final listener in [..._listeners]) {
      listener();
    }
  }

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
}

void main() {
  group('InlineSpinner', () {
    test('spins in the info color unless told otherwise', () async {
      await testNocterm('spinner colors', size: const Size(4, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_themed(const InlineSpinner()));
        expect(
          tester.terminalState.getCellAt(0, 0)!.style.color,
          appThemeDefault.info.text,
        );

        await tester.pumpComponent(
          _themed(
            InlineSpinner(
              color: appThemeDefault.accent.text,
              backgroundColor: appThemeDefault.surfaceChip,
            ),
          ),
        );
        final cell = tester.terminalState.getCellAt(0, 0)!.style;
        expect(cell.color, appThemeDefault.accent.text);
        expect(cell.backgroundColor, appThemeDefault.surfaceChip);
      });
    });

    test('advances a frame on its own clock and stops when gone', () async {
      await testNocterm('spinner frames', size: const Size(4, 1), (
        tester,
      ) async {
        await tester.pumpComponent(_themed(const InlineSpinner()));
        final first = tester.terminalState.getCellAt(0, 0)!.char;

        await Future<void>.delayed(const Duration(milliseconds: 150));
        await tester.pump();
        expect(tester.terminalState.getCellAt(0, 0)!.char, isNot(first));

        await tester.pumpComponent(const SizedBox());
      });
    });

    test('holds its frame in a still scope, and moves once let go', () async {
      await testNocterm('spinner still', size: const Size(4, 1), (
        tester,
      ) async {
        final stillness = _Stillness();
        String glyph() => tester.terminalState.getCellAt(0, 0)!.char;
        Future<void> settle() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          await tester.pump();
        }

        await tester.pumpComponent(
          _themed(
            ValueListenableBuilder<bool>(
              valueListenable: stillness,
              builder: (context, still, _) =>
                  Motion(still: still, child: const InlineSpinner()),
            ),
          ),
        );
        final first = glyph();
        await settle();
        expect(glyph(), first);

        stillness.value = false;
        await tester.pump();
        await settle();
        final moved = glyph();
        expect(moved, isNot(first));

        stillness.value = true;
        await tester.pump();
        await settle();
        expect(glyph(), moved);
      });
    });
  });
}
