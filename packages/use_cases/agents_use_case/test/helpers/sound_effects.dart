import 'package:cancellation/cancellation.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sound_effects_repository/sound_effects_repository.dart';

class _Effects extends Mock implements SoundEffectsRepository {}

void registerSoundFallbacks() {
  registerFallbackValue(CancellationToken.none);
  registerFallbackValue(callStartSound);
}

SoundEffectsRepository mutedEffects() {
  final effects = _Effects();
  when(
    () => effects.playSound(
      any(),
      loop: any(named: 'loop'),
      cancellation: any(named: 'cancellation'),
    ),
  ).thenAnswer((_) async => const SoundSkipped(SoundIssue.disabled));
  return effects;
}
