import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:test/test.dart';

void main() {
  final schema = buildConfigSchema(
    defaultSystemPrompt: 'test prompt',
    defaultTheme: 'Jelly Bean',
    availableThemes: const ['Jelly Bean', 'Neo'],
  );

  test(
    'app settings default to the given theme with effects and colors on',
    () {
      final app = schema.keys.app;
      expect(app.themeName.defaultValue(), 'Jelly Bean');
      expect(app.themeEffects.defaultValue(), isTrue);
      expect(app.mathColors.defaultValue(), isTrue);
    },
  );

  test('offers every available theme by its own name', () {
    final field = schema.keys.app.themeName.field as EnumField<String>;
    expect(field.options(), ['Jelly Bean', 'Neo']);
    expect(field.optionLabel('Neo'), 'Neo');
  });

  test('sound effects are on by default and update immediately', () {
    final sounds = schema.keys.app.soundEffects;
    expect(sounds.path, ['app', 'soundEffects']);
    expect(sounds.defaultValue(), isTrue);
    expect(sounds.effect, ConfigEffect.live);
    expect(sounds.field.label, 'Sound effects');
  });

  test('arrow adjustments reach all 42 voices and wrap in both directions', () {
    final voice = schema.keys.chat.voice;
    final field = voice.field;
    final start = voice.defaultValue();
    var value = start;
    final labels = <String>{};
    for (var i = 0; i < 42; i++) {
      labels.add(field.format(value));
      value = field.adjust(value, 1);
    }
    expect(labels, hasLength(42));
    expect(value, start);
    expect(field.adjust(start, -1), field.adjust(start, 41));
  });

  group('the info page', () {
    final info = schema.layout.pageById('info')! as ConfigInfoPage;

    test('selects the six app rows and one row per tool', () {
      expect(info.rowCount(0), 6);
      expect(info.rowCount(2), 8);
    });

    test('scrolls each selected row to its place past the headings', () {
      expect(info.visualIndex(0, 2), 0);
      expect(info.visualIndex(3, 2), 4);
      expect(info.visualIndex(5, 2), 7);
      expect(info.visualIndex(6, 2), 10);
      expect(info.visualIndex(7, 2), 11);
    });
  });
}
