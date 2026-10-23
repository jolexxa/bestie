import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('Covered', () {
    Future<bool?> read(Component Function(Component probe) wrap) async {
      bool? covered;
      await testNocterm('covered', size: const Size(4, 1), (tester) async {
        await tester.pumpComponent(
          wrap(
            Builder(
              builder: (context) {
                covered = Covered.of(context);
                return const SizedBox();
              },
            ),
          ),
        );
      });
      return covered;
    }

    test('reads uncovered where no scope is above', () async {
      expect(await read((probe) => probe), isFalse);
    });

    test('reads the nearest scope', () async {
      expect(
        await read((probe) => Covered(covered: true, child: probe)),
        isTrue,
      );
    });

    test('notifies when it is covered or uncovered', () {
      const child = SizedBox();
      const covered = Covered(covered: true, child: child);
      const shown = Covered(covered: false, child: child);
      expect(covered.updateShouldNotify(covered), isFalse);
      expect(shown.updateShouldNotify(covered), isTrue);
    });
  });
}
