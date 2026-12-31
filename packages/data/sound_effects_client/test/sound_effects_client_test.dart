import 'package:audio_protocol/audio_protocol.dart';
import 'package:cancellation/cancellation.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:sound_effects_client/sound_effects_client.dart';
import 'package:test/test.dart';

class _Output extends Mock implements ClipOutput {}

class _Track extends Mock implements SoundPlayback {}

void main() {
  final directory = p.join('Bestie release', 'share', 'sounds');
  late _Output output;
  late SoundEffectsClient client;

  setUp(() {
    output = _Output();
    client = SoundEffectsClient(output: output, directory: directory);
  });

  test('prepares all bundled clips without playing audio', () async {
    when(
      () => output.preload(any()),
    ).thenAnswer((_) async => AudioPreparationResult.incomplete);

    expect(await client.preload(), AudioPreparationResult.incomplete);
    verify(
      () => output.preload([
        p.join(directory, 'call_start.wav'),
        p.join(directory, 'call_ring.wav'),
        p.join(directory, 'call_ready.wav'),
        p.join(directory, 'call_end.wav'),
      ]),
    ).called(1);
    verifyNoMoreInteractions(output);
  });

  test('forwards the controls and returns the original track', () async {
    final request = CancellationTokenSource();
    final track = _Track();
    final accepted = SoundStarted(track);
    when(
      () => output.play(
        p.join(directory, 'call_ring.wav'),
        loop: true,
        volume: .25,
        cancellation: request.token,
      ),
    ).thenAnswer((_) async => accepted);

    final result = await client.play(
      SoundEffect.callRing,
      loop: true,
      volume: .25,
      cancellation: request.token,
    );

    expect(result, same(accepted));
  });
}
