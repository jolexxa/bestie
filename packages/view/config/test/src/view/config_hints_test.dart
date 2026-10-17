import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

void main() {
  test('browsing offers close and the next page', () {
    expect(configHintsFor(editing: false), const [
      KeyHint('Esc', 'Close'),
      KeyHint('Tab', 'Pages'),
    ]);
  });

  test('typing a value offers cancel and a line break', () {
    expect(configHintsFor(editing: true), const [
      KeyHint('Esc', 'Cancel'),
      KeyHint('Ctrl+N', 'Newline'),
    ]);
  });
}
