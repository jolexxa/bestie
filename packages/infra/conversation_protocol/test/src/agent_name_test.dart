import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('AgentName.parse', () {
    test('accepts a short name, in capitals', () {
      expect(
        AgentName.parse(' scout '),
        isA<AgentNameAccepted>().having(
          (accepted) => accepted.name,
          'name',
          'SCOUT',
        ),
      );
    });

    test('accepts six letters, digits, _ and -', () {
      expect(AgentName.parse('A1_b-2'), isA<AgentNameAccepted>());
    });

    test('rejects a name longer than the label column', () {
      expect(AgentName.parse('RESEARCH'), isA<AgentNameRejected>());
    });

    test('rejects an empty name', () {
      expect(AgentName.parse('  '), isA<AgentNameRejected>());
    });

    test('rejects a name not led by a letter', () {
      expect(AgentName.parse('1ST'), isA<AgentNameRejected>());
    });

    test('reads a reserved name, which only starting an agent refuses', () {
      expect(AgentName.parse('bestie'), isA<AgentNameAccepted>());
    });

    test('rejects spaces and symbols', () {
      expect(AgentName.parse('A B'), isA<AgentNameRejected>());
      expect(AgentName.parse('HI!'), isA<AgentNameRejected>());
    });
  });
}
