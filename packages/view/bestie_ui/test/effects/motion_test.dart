import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

class _Reading extends StatelessComponent {
  const _Reading();

  @override
  Component build(BuildContext context) =>
      Text(Motion.isStill(context) ? 'still' : 'moving');
}

void main() {
  test('moves when no scope says otherwise', () async {
    await testNocterm('motion default', size: const Size(10, 1), (
      tester,
    ) async {
      await tester.pumpComponent(const _Reading());
      expect(tester.terminalState.getText().trim(), 'moving');
    });
  });

  test('readers follow a still scope', () async {
    await testNocterm('motion scope', size: const Size(10, 1), (
      tester,
    ) async {
      await tester.pumpComponent(
        const Motion(still: true, child: _Reading()),
      );
      expect(tester.terminalState.getText().trim(), 'still');
    });
  });

  test('tells readers only when the switch flips', () {
    const still = Motion(still: true, child: SizedBox());
    expect(
      still.updateShouldNotify(const Motion(still: true, child: SizedBox())),
      isFalse,
    );
    expect(
      still.updateShouldNotify(const Motion(still: false, child: SizedBox())),
      isTrue,
    );
  });
}
