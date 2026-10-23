import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

void main() {
  group('AppMode', () {
    test('names the chat', () {
      expect(AppMode.chat.label, 'Chat');
    });

    test('cycles through its modes both ways', () {
      expect(AppMode.modes, [AppMode.chat]);
      expect(AppMode.chat.next, AppMode.chat);
      expect(AppMode.chat.previous, AppMode.chat);
    });
  });
}
