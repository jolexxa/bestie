import 'dart:io';

import 'package:args/args.dart';

import 'src/mixer_fixture.dart';

/// Check the native mixer without requesting any audio hardware.
void main(List<String> arguments) {
  final parser = ArgParser()
    ..addOption('release', help: 'Use the assets in an unpacked release.')
    ..addFlag(
      'benchmark',
      negatable: false,
      help: 'Measure callback time with 2, 4 and 8 simultaneous sources.',
    )
    ..addFlag('help', abbr: 'h', negatable: false);
  final args = parser.parse(arguments);
  if (args.flag('help') || args.rest.isNotEmpty) {
    stdout.writeln('Usage: dart tool/verify_audio_runtime.dart [options]');
    stdout.writeln(parser.usage);
    if (args.rest.isNotEmpty) exitCode = 64;
    return;
  }
  verifyMixer(
    release: args.option('release'),
    benchmark: args.flag('benchmark'),
  );
}
