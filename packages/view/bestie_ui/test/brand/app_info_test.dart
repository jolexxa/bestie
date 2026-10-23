import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

void main() {
  test('AppInfo carries the version and description it is given', () {
    final version = ['1', '2', '3'].join('.');
    final info = AppInfo(version: version, description: 'a terminal chat');
    expect(info.version, '1.2.3');
    expect(info.description, 'a terminal chat');
  });
}
