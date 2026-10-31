import 'package:prompt_builder/prompt_builder.dart';
import 'package:test/test.dart';

void main() {
  test('goes without a headline until it has said something', () {
    const subagent = RunningSubagent(name: 'SCOUT');

    expect(subagent.name, 'SCOUT');
    expect(subagent.headline, isNull);
  });
}
