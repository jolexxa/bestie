import 'package:bestie_chat_view/src/view/details/detail_accent_theme.dart';
import 'package:bestie_chat_view/src/view/details/item_details.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

void main() {
  group('DetailAccentTheme', () {
    final theme = appThemeDefault;

    test('resolves each accent to its ink', () {
      expect(DetailAccent.normal.resolve(theme), theme.text);
      expect(DetailAccent.muted.resolve(theme), theme.textMuted);
      expect(DetailAccent.error.resolve(theme), theme.danger.text);
      expect(DetailAccent.success.resolve(theme), theme.success.text);
      expect(DetailAccent.running.resolve(theme), theme.info.text);
      expect(DetailAccent.emphasis.resolve(theme), theme.special.text);
    });
  });
}
