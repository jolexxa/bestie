import 'package:completion_protocol/completion_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Authority extends Mock implements LaunchAuthority {}

void main() {
  for (final grant in [true, false]) {
    test('consuming a permit is final even when authorization is $grant', () {
      final authority = _Authority();
      when(() => authority.current).thenReturn(grant);
      final permit = LaunchPermit(authority);
      expect(permit.refused, isFalse);
      expect(permit.consume(), grant);
      expect(permit.refused, !grant);
      expect(permit.consume(), isFalse);
      verify(() => authority.current).called(1);
    });
  }

  test('an expired permit cannot consult the previous owner', () {
    final authority = _Authority();
    final permit = LaunchPermit(authority)..expire();
    expect(permit.consume(), isFalse);
    verifyZeroInteractions(authority);
  });

  test('an unrestricted permit also prevents replay', () {
    final permit = LaunchPermit.unrestricted();
    expect(permit.consume(), isTrue);
    expect(permit.consume(), isFalse);
  });
}
