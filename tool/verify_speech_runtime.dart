import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/speech_runtime.dart';

import 'src/helpers.dart';

/// Exercise synthetic speech, resampling and paired audio buffers offline.
/// This verifier never requests a microphone or playback device.
Future<void> main(List<String> arguments) async {
  final parser = ArgParser();
  const models = ['asr', 'tts', 'voice'];
  for (final path in [
    'release',
    'miniaudio',
    'webrtc',
    'nemo',
    'ptts',
    ...models,
  ]) {
    parser.addOption(path);
  }
  final args = parser.parse(arguments);
  final release = args.option('release');
  String resolve(String option, String stem) {
    final override = args.option(option);
    if (override != null) return p.absolute(override);
    final name = Platform.isWindows
        ? '$stem.dll'
        : Platform.isMacOS
        ? 'lib$stem.dylib'
        : 'lib$stem.so';
    if (release == null) {
      final package = switch (option) {
        'miniaudio' => 'miniaudio_dart',
        'webrtc' => 'webrtc_audio_processing_dart',
        'nemo' => 'nemo_speech_dart',
        'ptts' => 'ptts_dart',
        _ => throw ArgumentError(option),
      };
      return p.join(
        repoRoot().path,
        'packages',
        'ffi',
        package,
        'assets',
        'native',
        hostAssetSubdir(),
        name,
      );
    }
    final directory = option == 'nemo' ? 'lib/speech/nemo' : 'lib';
    return p.absolute(release, directory, name);
  }

  final result =
      await LocalSpeechRuntime.offline(
        adapterPath: resolve('miniaudio', 'bestie_miniaudio'),
      ).verify(
        SpeechLibraries(
          webrtc: resolve('webrtc', 'bestie_webrtc_apm'),
          nemo: resolve('nemo', 'nemo_speech_adapter'),
          ptts: resolve('ptts', 'ptts_adapter'),
        ),
        models.any(args.wasParsed)
            ? SpeechModels(
                asr: args.option('asr') ?? '',
                tts: args.option('tts') ?? '',
                voice: args.option('voice') ?? '',
              )
            : null,
      );
  if (result case SpeechVerificationFailed(:final reason)) {
    stderr.writeln(reason);
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'Verified local duplex, AEC3, NeMo recognition and Phonon synthesis.',
  );
}
