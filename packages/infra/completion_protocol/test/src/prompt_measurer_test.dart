import 'package:completion_protocol/completion_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('a count is independent of whether a prompt fits', () {
    const count = ExactTokenCount(201, effectiveLimit: 200);
    expect(count.tokens, 201);
    expect(count.effectiveLimit, 200);
  });

  test('estimates can omit a limit', () {
    const count = EstimatedTokenCount(30);
    expect(count.tokens, 30);
    expect(count.effectiveLimit, isNull);
  });

  test('a missing measurement is distinct from an empty prompt', () {
    const PromptMeasurement result = MeasurementUnavailable();
    expect(result, isNot(isA<PromptTokenCount>()));
  });
}
