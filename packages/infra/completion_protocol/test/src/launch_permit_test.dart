import 'package:completion_protocol/completion_protocol.dart';
import 'package:test/test.dart';

void main() {
  for (final grant in [true, false]) {
    test('consuming a permit is final even when authorization is $grant', () {
      var calls = 0;
      final permit = LaunchPermit(() {
        calls++;
        return grant;
      });
      expect(permit.refused, isFalse);
      expect(permit.consume(), grant);
      expect(permit.refused, !grant);
      expect(permit.consume(), isFalse);
      expect(calls, 1);
    });
  }
}
