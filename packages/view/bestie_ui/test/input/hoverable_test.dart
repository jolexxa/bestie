import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

Component _two() => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (final name in ['one', 'two'])
      Hoverable(
        builder: (context, {required hovered}) =>
            Text(hovered ? '$name hovered' : name),
      ),
    const SizedBox(height: 1),
  ],
);

void main() {
  group('Hoverable', () {
    test('lets go of the hover once the pointer moves on', () async {
      await testNocterm('hover moves on', size: const Size(20, 3), (
        tester,
      ) async {
        await tester.pumpComponent(_two());

        await tester.hover(0, 0);
        expect(tester.terminalState, containsText('one hovered'));

        await tester.hover(0, 1);
        expect(tester.terminalState, isNot(containsText('one hovered')));
        expect(tester.terminalState, containsText('two hovered'));

        await tester.hover(0, 2);
        expect(tester.terminalState, isNot(containsText('hovered')));
      });
    });

    test('gives the click to the innermost Hoverable under it', () async {
      final taps = <String>[];
      await testNocterm('innermost click', size: const Size(20, 2), (
        tester,
      ) async {
        await tester.pumpComponent(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Hoverable(
                onTap: () => taps.add('row'),
                builder: (context, {required hovered}) => Row(
                  children: [
                    const Text('row '),
                    Hoverable(
                      onTap: () => taps.add('button'),
                      builder: (context, {required hovered}) =>
                          const Text('button'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

        await tester.tap(5, 0);
        expect(taps, ['button']);

        await tester.tap(1, 0);
        expect(taps, ['button', 'row']);
      });
    });
  });
}
