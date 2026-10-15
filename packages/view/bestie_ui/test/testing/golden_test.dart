import 'dart:io';

import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _size = Size(10, 2);

void main() {
  late Directory scratch;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('bestie_golden');
  });

  tearDown(() {
    scratch.deleteSync(recursive: true);
  });

  test('screen text trims trailing spaces and keeps blank rows', () async {
    await testNocterm('screen text', size: _size, (tester) async {
      await tester.pumpComponent(const Text('hello'));
      expect(screenText(tester), 'hello\n');
    });
  });

  test('matches the committed golden', () async {
    await testNocterm('golden match', size: _size, (tester) async {
      await tester.pumpComponent(const Text('hello'));
      await expectGolden(tester, 'hello', environment: const {});
    });
  });

  test('reports a mismatch with both screens', () async {
    await testNocterm('golden mismatch', size: _size, (tester) async {
      await tester.pumpComponent(const Text('other'));
      await expectLater(
        expectGolden(tester, 'hello', environment: const {}),
        throwsA(
          isA<GoldenMismatch>()
              .having((e) => e.expected, 'expected', 'hello\n\n')
              .having((e) => e.actual, 'actual', 'other\n\n')
              .having((e) => e.toString(), 'message', contains('hello.txt')),
        ),
      );
    });
  });

  test('a missing golden is a mismatch against nothing', () async {
    await testNocterm('golden missing', size: _size, (tester) async {
      await tester.pumpComponent(const Text('new'));
      await expectLater(
        expectGolden(tester, 'new', root: scratch, environment: const {}),
        throwsA(
          isA<GoldenMismatch>().having((e) => e.expected, 'expected', ''),
        ),
      );
    });
  });

  test('writes the golden when asked to update', () async {
    await testNocterm('golden update', size: _size, (tester) async {
      await tester.pumpComponent(const Text('new'));
      await expectGolden(
        tester,
        'new',
        root: scratch,
        environment: const {updateGoldensVariable: '1'},
      );
      expect(
        File('${scratch.path}/test/goldens/new.txt').readAsStringSync(),
        'new\n\n',
      );
      await expectGolden(tester, 'new', root: scratch, environment: const {});
    });
  });
}
