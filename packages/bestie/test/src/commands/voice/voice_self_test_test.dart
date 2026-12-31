import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/commands/voice/voice_self_test.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:voice_self_test_use_case/voice_self_test_use_case.dart';

class _Agents extends Mock implements AgentsUseCase {}

class _Test extends Mock implements VoiceSelfTestUseCase {}

class _Setup extends Mock implements Pane {}

void main() {
  late _Agents agents;
  late _Setup setup;
  late VoiceSelfTestHost host;

  void command(CommandResult result) {
    when(() => agents.commands).thenReturn([
      Command(
        id: 'voice.call',
        title: 'Call VOICE',
        description: '',
        group: 'Voice',
        availability: const Stream.empty(),
        body: CommandFlow(invoke: (_) async => result),
      ),
    ]);
  }

  setUp(() {
    agents = _Agents();
    setup = _Setup();
    host = VoiceSelfTestHost(_Test());
    when(() => agents.voiceState).thenReturn(const VoiceCallState());
  });

  test('requires an idle call and a visible installation choice', () async {
    command(CommandShowPane(setup));
    when(() => setup.content('')).thenAnswer(
      (_) => Stream.value(
        const PaneContent([
          PaneSection(
            rows: [
              PaneRow(id: 'install', label: 'Download and install'),
            ],
          ),
        ]),
      ),
    );
    expect(await host.showsSetup(agents), isTrue);
    verify(() => setup.content('')).called(1);
    when(() => agents.voiceState).thenReturn(
      const VoiceCallState(phase: VoicePhase.connecting),
    );
    expect(await host.showsSetup(agents), isFalse);
    verifyNever(() => setup.content(''));
  });

  test(
    'missing call command, rejection and an empty pane fail the check',
    () async {
      when(() => agents.commands).thenReturn([]);
      expect(await host.showsSetup(agents), isFalse);
      command(const CommandRejected('busy'));
      expect(await host.showsSetup(agents), isFalse);
      command(CommandShowPane(setup));
      when(() => setup.content('')).thenAnswer(
        (_) => Stream.value(const PaneContent.empty()),
      );
      expect(await host.showsSetup(agents), isFalse);
    },
  );
}
