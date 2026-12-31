/// Playback of sounds shipped with Bestie.
library;

import 'package:audio_protocol/audio_protocol.dart';
import 'package:cancellation/cancellation.dart';
import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;

/// Each bundled clip can be used by any number of independent tracks.
@model
enum SoundEffect {
  callStart('call_start.wav'),
  callRing('call_ring.wav'),
  callReady('call_ready.wav'),
  callEnd('call_end.wav');

  const SoundEffect(this.fileName);

  final String fileName;
}

@dataSource
class SoundEffectsClient {
  SoundEffectsClient({required ClipOutput output, required String directory})
    : _output = output,
      _directory = directory;

  final ClipOutput _output;
  final String _directory;

  String _path(SoundEffect effect) => p.join(_directory, effect.fileName);

  Future<AudioPreparationResult> preload() =>
      _output.preload(SoundEffect.values.map(_path).toList(growable: false));

  Future<PlayResult> play(
    SoundEffect sound, {
    required bool loop,
    required double volume,
    required CancellationToken cancellation,
  }) => _output.play(
    _path(sound),
    loop: loop,
    volume: volume,
    cancellation: cancellation,
  );
}
