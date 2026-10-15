import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('composeCompactionMemoryText', () {
    test('frames the summary as what replaced the folded history', () {
      expect(
        composeCompactionMemoryText('We talked.'),
        'The conversation history before this point was compacted into the '
        'following summary:\n\n<summary>\nWe talked.\n</summary>',
      );
    });

    test('an empty summary is still framed', () {
      expect(
        composeCompactionMemoryText(''),
        endsWith('<summary>\n\n</summary>'),
      );
    });
  });
}
