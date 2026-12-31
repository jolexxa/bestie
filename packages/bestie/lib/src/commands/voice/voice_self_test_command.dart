import 'package:args/args.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:bestie/src/commands/headless_command.dart';
import 'package:intentions/intentions.dart';
import 'package:io/io.dart';
import 'package:voice_self_test_use_case/voice_self_test_use_case.dart';

@view
final class VoiceSelfTestCommand extends HeadlessCommand {
  VoiceSelfTestCommand(this._host, this._output, super.errors) {
    argParser.addFlag(
      _install,
      negatable: false,
      help: 'Download and install the voice models if absent (1.38 GB).',
    );
  }

  static const _install = 'install-test-pack';
  final CommandHost _host;
  final StringSink _output;

  @override
  String get name => 'voice-self-test';

  @override
  List<String> get aliases => const ['--voice-self-test'];

  @override
  String get operation => 'Voice self-test';

  @override
  String get description =>
      'Check local speech without opening the microphone or speakers.';

  @override
  Future<int> execute(ArgResults options) async {
    final result = await _host.verifyVoice(
      options.flag(_install)
          ? VoiceTestMode.installIfAbsent
          : VoiceTestMode.offline,
    );
    switch (result) {
      case VoiceSelfTestPassed(:final modelsVerified):
        _output.writeln('Voice self-test passed (models: $modelsVerified)');
        return ExitCode.success.code;
      case VoiceSelfTestFailed(:final reason):
        return failure(reason);
    }
  }
}
