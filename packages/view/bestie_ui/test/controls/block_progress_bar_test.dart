import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

Component _bar(double fraction, {double width = 10}) => Row(
  children: [
    SizedBox(
      width: width,
      height: 1,
      child: BlockProgressBar(
        fraction: fraction,
        color: appThemeDefault.accent.text,
        track: appThemeDefault.textFaint,
      ),
    ),
  ],
);

void main() {
  group('BlockProgressBar', () {
    test('fills its share of the width and tracks the rest', () async {
      await testNocterm('progress', size: const Size(10, 1), (tester) async {
        await tester.pumpComponent(_bar(0.3));
        expect(screenText(tester), '███░░░░░░░');
        expect(
          tester.terminalState.getCellAt(2, 0)!.style.color,
          appThemeDefault.accent.text,
        );
        expect(
          tester.terminalState.getCellAt(3, 0)!.style.color,
          appThemeDefault.textFaint,
        );
      });
    });

    test('is all track when empty and all fill when full', () async {
      await testNocterm('ends', size: const Size(10, 1), (tester) async {
        await tester.pumpComponent(_bar(0));
        expect(screenText(tester), '░' * 10);
        await tester.pumpComponent(_bar(1));
        expect(screenText(tester), '█' * 10);
      });
    });

    test('draws nothing without width', () async {
      await testNocterm('no width', size: const Size(10, 1), (tester) async {
        await tester.pumpComponent(_bar(0.5, width: 0));
        expect(screenText(tester), isEmpty);
      });
    });
  });
}
