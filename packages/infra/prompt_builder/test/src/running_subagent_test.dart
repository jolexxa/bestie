import 'package:prompt_builder/prompt_builder.dart';
import 'package:test/test.dart';

void main() {
  test('carries the original assignment for compaction', () {
    const subagent = RunningSubagent(name: 'SCOUT', task: 'Review the docs');

    expect(subagent.name, 'SCOUT');
    expect(subagent.task, 'Review the docs');
  });
}
