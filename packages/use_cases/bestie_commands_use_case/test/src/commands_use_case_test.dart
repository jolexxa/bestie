import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:command_protocol/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import 'helpers.dart';

CommandContribution _contributing(List<Command> commands) {
  final contribution = MockContribution();
  when(() => contribution.commands).thenReturn(commands);
  return contribution;
}

void main() {
  group('CommandsUseCase', () {
    test('snapshots contributions in order into one stable catalog', () async {
      final stop = simpleCommand('tools.stopJobs');
      final download = simpleCommand('models.download');
      final useCase = CommandsUseCase(
        contributions: [
          _contributing([stop]),
          _contributing([download]),
        ],
      );
      expect(useCase.commands.map((c) => c.id), [
        'tools.stopJobs',
        'models.download',
      ]);
      expect(useCase.commands.first, same(stop));
      expect(useCase.commands, same(useCase.commands));
      expect(useCase.commands.clear, throwsUnsupportedError);
      await useCase.dispose();
    });

    test('tolerates an empty contribution list', () async {
      final useCase = CommandsUseCase(contributions: const []);
      expect(useCase.commands, isEmpty);
      expect(useCase.session, isA<CommandSessionClosed>());
      await useCase.dispose();
    });

    test('rejects duplicate command ids', () {
      expect(
        () => CommandsUseCase(
          contributions: [
            _contributing([simpleCommand('a.b')]),
            _contributing([simpleCommand('a.b')]),
          ],
        ),
        throwsArgumentError,
      );
    });
  });
}
