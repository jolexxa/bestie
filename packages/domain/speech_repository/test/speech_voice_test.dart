import 'package:path/path.dart' as p;
import 'package:speech_repository/speech_repository.dart';
import 'package:test/test.dart';

void main() {
  test('English voices have unique names and safe pack filenames', () {
    const voices = SpeechVoice.values;
    expect(voices, hasLength(42));
    expect(voices.map((voice) => voice.label).toSet(), hasLength(42));
    expect(voices.map((voice) => voice.id).toSet(), hasLength(42));
    for (final voice in voices) {
      expect(voice.id, matches(RegExp(r'^[A-Za-z0-9_-]{16}$')));
      expect(
        voice.pathIn('voices'),
        p.join('voices', '${voice.id}.safetensors'),
      );
    }
    expect(voices.where((voice) => voice.locale == 'en-gb'), hasLength(15));
    expect(voices.where((voice) => voice.locale == 'en-us'), hasLength(15));
    expect(
      voices.where((voice) => voice.locale == 'characters'),
      hasLength(12),
    );
  });

  test('Tilly UK is the default and Grub the Ogre is selectable', () {
    expect(SpeechVoice.defaultVoice, SpeechVoice.tilly);
    expect(SpeechVoice.tilly.locale, 'en-gb');
    expect(SpeechVoice.tilly.filename, '4rdlkbxRv4m3UQTW.safetensors');
    expect(SpeechVoice.grubTheOgre.label, 'Grub the Ogre');
    expect(SpeechVoice.grubTheOgre.locale, 'characters');
    expect(SpeechVoice.grubTheOgre.filename, 'cYtsRSxV5q9IMehn.safetensors');
  });
}
