import 'dart:async';

import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:bestie/src/app/app_context.dart';
import 'package:bestie/src/app/tools/mcp_connections.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:mcp_use_case/mcp_use_case.dart';
import 'package:speech_runtime/speech_runtime.dart';

/// Exercises the packaged session and speech path without a real audio device.
Future<void> verifyVoice(AppContext app, {required bool install}) async {
  final downloads = app.downloads;
  var state = await downloads.refreshSpeechPack();
  if (state.status == SpeechPackStatus.absent) {
    final session = await AppSession.open(
      app,
      workingDirectory: app.platform.workingDirectory,
      launch: McpLaunch(const [], const {}),
      mode: McpStartupMode.interactive,
    );
    if (session is! AppSession) throw StateError('Cannot start chat.');
    try {
      final agents = session.agentsUseCase;
      final command = agents.commands.singleWhere((c) => c.id == 'voice.call');
      final result = await (command.body as CommandFlow).invoke(
        const Answers.empty(),
      );
      if (result is! CommandShowPane || agents.voiceState.active) {
        throw StateError('Call did not open setup.');
      }
      final content = await result.pane.content('').first;
      if (!content.rows.any((row) => row.label == 'Download and install') ||
          downloads.speechPack.status != SpeechPackStatus.absent) {
        throw StateError('Unexpected voice setup state.');
      }
    } finally {
      await session.dispose();
    }
  }
  if (install && state.status == SpeechPackStatus.absent) {
    state = await downloads.downloadSpeechPack();
    if (state.status == SpeechPackStatus.active) {
      state = await downloads.speechPacks
          .firstWhere(
            (next) => next.status != SpeechPackStatus.active,
          )
          .timeout(const Duration(minutes: 30));
    }
  }
  final models = state.pack;
  if (models == null && (install || state.status != SpeechPackStatus.absent)) {
    throw StateError(state.reason ?? 'Speech pack status: ${state.status}');
  }
  final paths = app.speechPaths;
  await verifySpeechRuntime(
    miniaudio: paths.miniaudio,
    webrtc: paths.webrtc,
    nemo: paths.nemo,
    asr: models?.asr,
    tts: models?.tts,
    codec: models?.codec,
    tokenizer: models?.tokenizer,
  );
}
