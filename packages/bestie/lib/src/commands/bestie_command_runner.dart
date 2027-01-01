import 'package:args/command_runner.dart';
import 'package:bestie/src/commands/acp/acp_command.dart';
import 'package:bestie/src/commands/chat/chat_command.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:bestie/src/commands/gpu/gpu_command.dart';
import 'package:bestie/src/commands/sandbox/sandbox_grant_command.dart';
import 'package:bestie/src/commands/voice/voice_self_test_command.dart';
import 'package:intentions/intentions.dart';

@view
final class BestieCommandRunner extends CommandRunner<int> {
  BestieCommandRunner(
    CommandHost host, {
    required bool isWindows,
    required StringSink output,
    required StringSink errors,
  }) : super('bestie', 'Run Bestie with no arguments to open chat.') {
    addCommand(ChatCommand(host));
    addCommand(AcpCommand(host, errors));
    addCommand(GpuCommand(host, output, errors));
    addCommand(VoiceSelfTestCommand(host, output, errors));
    if (isWindows) addCommand(SandboxGrantCommand(host));
  }

  @override
  Future<int?> run(Iterable<String> args) =>
      super.run(args.isEmpty ? const ['chat'] : args);
}
