/// Playback of sounds shipped with Bestie.
library;

import 'package:audio_protocol/audio_protocol.dart';
import 'package:cancellation/cancellation.dart';
import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;

/// Each bundled clip can be used by any number of independent tracks.
@model
enum SoundEffect { callStart, callRing, callReady, callEnd }

/// File names belong to the asset boundary.
extension SoundAssetName on SoundEffect {
  String get fileName => switch (this) {
    SoundEffect.callStart => 'call_start.wav',
    SoundEffect.callRing => 'call_ring.wav',
    SoundEffect.callReady => 'call_ready.wav',
    SoundEffect.callEnd => 'call_end.wav',
  };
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
