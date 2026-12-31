/// Offline diagnostics for the application’s local voice stack.
library;

import 'dart:async';

import 'package:asset_download_repository/asset_download_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:speech_repository/speech_repository.dart';

@model
enum VoiceTestMode { offline, installIfAbsent }

@model
sealed class VoiceSelfTestStep {
  const VoiceSelfTestStep();
}

@model
final class CheckVoiceSetup extends VoiceSelfTestStep {
  const CheckVoiceSetup();
}

@model
sealed class VoiceSelfTestResult extends VoiceSelfTestStep {
  const VoiceSelfTestResult();
}

@model
final class VoiceSelfTestPassed extends VoiceSelfTestResult {
  const VoiceSelfTestPassed({required this.modelsVerified});
  final bool modelsVerified;
}

@model
final class VoiceSelfTestFailed extends VoiceSelfTestResult {
  const VoiceSelfTestFailed(this.reason);
  final String reason;
}

/// Runs synthetic audio on a clean installation or with a verified pack.
@useCase
class VoiceSelfTestUseCase {
  const VoiceSelfTestUseCase({
    required AssetDownloadRepository downloads,
    required SpeechRepository speech,
  }) : _downloads = downloads,
       _speech = speech;

  final AssetDownloadRepository _downloads;
  final SpeechRepository _speech;

  Future<VoiceSelfTestStep> begin() async {
    final state = await _downloads.refreshSpeechPack();
    if (state.status == SpeechPackStatus.absent) return const CheckVoiceSetup();
    return _verifyPack(state);
  }

  /// First use must show setup without starting a download.
  Future<VoiceSelfTestResult> afterSetupCheck(VoiceTestMode mode) async {
    if (_downloads.speechPack.status != SpeechPackStatus.absent) {
      return const VoiceSelfTestFailed('Voice setup changed the speech pack.');
    }
    if (mode == VoiceTestMode.offline) return _verify(null);

    var state = await _downloads.downloadSpeechPack();
    if (state.status == SpeechPackStatus.active) {
      try {
        state = await _downloads.speechPacks
            .where((next) => next.status != SpeechPackStatus.active)
            .timeout(const Duration(minutes: 30))
            .first;
      } on TimeoutException {
        return const VoiceSelfTestFailed('Speech pack installation timed out.');
      }
    }
    return _verifyPack(state);
  }

  Future<VoiceSelfTestResult> _verifyPack(SpeechPackState state) async {
    final pack = state.pack;
    if (state.status != SpeechPackStatus.ready || pack == null) {
      return VoiceSelfTestFailed(
        state.reason ?? 'Speech pack status: ${state.status.name}',
      );
    }
    final access = await _downloads.acquireSpeechPack(pack);
    switch (access) {
      case SpeechPackRefused(:final reason):
        return VoiceSelfTestFailed(reason);
      case SpeechPackInUse():
        try {
          return await _verify(
            SpeechModels(
              asr: pack.asr,
              tts: pack.tts,
              codec: pack.codec,
              tokenizer: pack.tokenizer,
            ),
          );
        } finally {
          await access.release();
        }
    }
  }

  Future<VoiceSelfTestResult> _verify(SpeechModels? models) async =>
      switch (await _speech.verify(models)) {
        SpeechVerified() => VoiceSelfTestPassed(modelsVerified: models != null),
        SpeechVerificationFailed(:final reason) => VoiceSelfTestFailed(reason),
      };
}
