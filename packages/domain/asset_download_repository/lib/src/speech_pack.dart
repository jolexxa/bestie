import 'package:intentions/intentions.dart';

@model
enum SpeechPackStatus { absent, active, busy, paused, failed, ready }

@model
final class VerifiedSpeechPack {
  const VerifiedSpeechPack({
    required this.directory,
    required this.asr,
    required this.tts,
    required this.codec,
    required this.tokenizer,
  });

  final String directory;
  final String asr;
  final String tts;
  final String codec;
  final String tokenizer;
}

@model
final class SpeechPackState {
  const SpeechPackState({
    required this.status,
    this.transferredBytes = 0,
    this.verifiedBytes = 0,
    this.totalBytes = 0,
    this.installedBytes = 0,
    this.notices = '',
    this.reason,
    this.pack,
  });

  final SpeechPackStatus status;
  final int transferredBytes;
  final int verifiedBytes;
  final int totalBytes;
  final int installedBytes;
  final String notices;
  final String? reason;
  final VerifiedSpeechPack? pack;
}
