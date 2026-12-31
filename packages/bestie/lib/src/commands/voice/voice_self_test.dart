import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/tools/mcp_connections.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:voice_self_test_use_case/voice_self_test_use_case.dart';

/// Checks the first-run command in a temporary interactive session.
@PartOf(CommandHost)
class VoiceSelfTestHost {
  const VoiceSelfTestHost(this._test);

  final VoiceSelfTestUseCase _test;

  Future<VoiceSelfTestResult> run(AppContext app, VoiceTestMode mode) async {
    final step = await _test.begin();
    if (step is VoiceSelfTestResult) return step;
    final session = await AppSession.open(
      app,
      workingDirectory: app.platform.workingDirectory,
      launch: McpLaunch(const [], const {}),
      mode: McpStartupMode.interactive,
    );
    if (session is! AppSession) {
      return const VoiceSelfTestFailed('Cannot start chat.');
    }
    try {
      if (!await showsSetup(session.agentsUseCase)) {
        return const VoiceSelfTestFailed('Call did not open voice setup.');
      }
    } finally {
      await session.dispose();
    }
    return _test.afterSetupCheck(mode);
  }

  Future<bool> showsSetup(AgentsUseCase agents) async {
    final call = agents.commands
        .where((c) => c.id == 'voice.call')
        .singleOrNull;
    final body = call?.body;
    if (body is! CommandFlow) return false;
    final result = await body.invoke(const Answers.empty());
    if (result is! CommandShowPane || agents.voiceState.active) return false;
    final content = await result.pane.content('').first;
    return content.rows.any((row) => row.label == 'Download and install');
  }
}
