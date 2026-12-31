import 'package:agents_use_case/agents_use_case.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  final keys = ChatConfigKeys.defaults(defaultSystemPrompt: 'Be kind.');

  test('keys default to the prompt, compaction ratio, and tool cap', () {
    expect(keys.systemPrompt.defaultValue(), 'Be kind.');
    expect(keys.memoryCompactionRatio.defaultValue(), defaultCompactionRatio);
    expect(
      keys.maxToolCallCharacters.defaultValue(),
      defaultMaxToolCallCharacters,
    );
  });

  test('speech.voice saves a choice by name and defaults to Tilly', () {
    final voice = keys.voice;
    expect(voice.path, ['speech', 'voice']);
    expect(voice.defaultValue(), SpeechVoice.tilly);
    expect(voice.encode(SpeechVoice.grubTheOgre), 'grubTheOgre');
    expect(voice.decode('grubTheOgre'), SpeechVoice.grubTheOgre);
    expect(voice.decode('../elsewhere'), isNull);
    final field = voice.field as EnumField<SpeechVoice>;
    expect(field.options(), SpeechVoice.values);
    expect(field.format(SpeechVoice.grubTheOgre), 'Grub the Ogre');
  });

  test('speech.speed offers quarter steps from 0.75× to 2×', () {
    final speed = keys.speechSpeed;
    expect(speed.id, 'speech.speed');
    expect(speed.path, ['speech', 'speed']);
    expect(speed.defaultValue(), 1);
    final field = speed.field as EnumField<double>;
    expect(field.options(), [0.75, 1, 1.25, 1.5, 1.75, 2]);
    expect(field.customEditable, isFalse);
    expect(field.format(1), '1×');
    expect(field.format(1.25), '1.25×');
    expect(field.adjust(1, 1), 1.25);
    expect(field.adjust(1, -1), 0.75);
    expect(field.adjust(0.75, -1), 2);
    expect(field.adjust(2, 1), 0.75);
    expect(field.validate(1.1), isA<Invalid>());
    for (final option in field.options()) {
      expect(speed.encode(option), option);
      expect(speed.decode(option), option);
    }
    expect(speed.decode(1), 1.0);
    expect(speed.decode(2), 2.0);
  });

  test('legacy speeds resolve to the nearest supported choice', () {
    final speed = keys.speechSpeed;
    expect(speed.decode(0.8), 0.75);
    expect(speed.decode(0.9), 1);
    expect(speed.decode(1.1), 1);
    expect(speed.decode(1.15), 1.25);
    expect(speed.decode(1.9), 2);
  });

  test('invalid speeds remain unset', () {
    final speed = keys.speechSpeed;
    for (final invalid in [
      0.74,
      2.01,
      2.5,
      double.nan,
      double.infinity,
      '1.5',
      null,
    ]) {
      expect(speed.decode(invalid), isNull);
    }
  });

  test('shows the prompt as text and the numbers held to their ranges', () {
    expect(keys.systemPrompt.field, isA<OpaqueField<String>>());
    expect(keys.systemPrompt.field.maxLines, 8);
    expect(keys.memoryCompactionRatio.field, isA<NumericField<double>>());
    expect(keys.maxToolCallCharacters.field, isA<NumericField<int>>());
  });

  test('keeps the sampling where it was stored', () {
    final sampling = keys.sampling;

    expect(sampling.temperature.id, 'provider.sampling.temperature');
    expect(sampling.topP.path, ['provider', 'sampling', 'topP']);
    expect(sampling.frequencyPenalty.id, 'provider.sampling.frequency_penalty');
    expect(sampling.presencePenalty.path, [
      'provider',
      'sampling',
      'presencePenalty',
    ]);
    expect(sampling.seed.path, ['provider', 'sampling', 'seed']);
    expect(sampling.seed.defaultValue(), 0);
  });

  test('leaves sampling at the model default until chosen', () {
    final sampling = keys.sampling;

    expect(sampling.temperature.field.unsetLabel, 'model default');
    expect(sampling.topP.field.unsetLabel, 'model default');
    expect(sampling.seed.field.unsetLabel, isNull);
  });
}
