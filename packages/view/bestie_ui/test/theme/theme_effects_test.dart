import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

class _Motion extends StatelessComponent {
  const _Motion();

  @override
  Component build(BuildContext context) =>
      Text(ThemeEffects.of(context) ? 'moving' : 'still');
}

void main() {
  test('motion is on when no scope says otherwise', () async {
    await testNocterm('effects default', size: const Size(10, 1), (
      tester,
    ) async {
      await tester.pumpComponent(const _Motion());
      expect(tester.terminalState.getText().trim(), 'moving');
    });
  });

  test('readers follow the scope as it turns motion off and on', () async {
    await testNocterm('effects scope', size: const Size(10, 1), (
      tester,
    ) async {
      await tester.pumpComponent(
        const ThemeEffects(enabled: false, child: _Motion()),
      );
      expect(tester.terminalState.getText().trim(), 'still');

      await tester.pumpComponent(
        const ThemeEffects(enabled: false, child: _Motion()),
      );
      expect(tester.terminalState.getText().trim(), 'still');

      await tester.pumpComponent(
        const ThemeEffects(enabled: true, child: _Motion()),
      );
      expect(tester.terminalState.getText().trim(), 'moving');
    });
  });

  test('tells readers only when the switch flips', () {
    const on = ThemeEffects(enabled: true, child: SizedBox());
    expect(
      on.updateShouldNotify(
        const ThemeEffects(enabled: true, child: SizedBox()),
      ),
      isFalse,
    );
    expect(
      on.updateShouldNotify(
        const ThemeEffects(enabled: false, child: SizedBox()),
      ),
      isTrue,
    );
  });
}
