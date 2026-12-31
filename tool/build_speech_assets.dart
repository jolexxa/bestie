import 'dart:io';

import 'package:args/args.dart';

import 'src/helpers.dart';
import 'src/speech_assets.dart';
import 'src/webrtc_assets.dart';

/// Builds CPU speech libraries for the current host without fetching models.
Future<void> main(List<String> arguments) async {
  Directory.current = repoRoot();
  final host = hostAssetSubdir();
  final args =
      (ArgParser()
            ..addMultiOption(
              'reuse',
              allowed: ['miniaudio', 'webrtc', 'nemo', 'ptts'],
            )
            ..addOption('os', defaultsTo: host.split('/').first)
            ..addOption('arch', defaultsTo: host.split('/').last))
          .parse(arguments);
  final os = args.option('os')!;
  final arch = args.option('arch')!;
  if ('$os/$arch' != host || args.rest.isNotEmpty) {
    throw ArgumentError('Speech libraries must be built on target ($host).');
  }
  final hits = args.multiOption('reuse').toSet();
  await stageSpeechAssets(os, arch, hits);
  await stageWebRtcAssets(os, arch, hits);
}
