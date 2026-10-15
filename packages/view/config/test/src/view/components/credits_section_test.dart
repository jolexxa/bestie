import 'package:bestie_config_view/src/models/credits_document.dart';
import 'package:bestie_config_view/src/view/components/credits_section.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:test/test.dart';

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

const _markdown = '''
# Credits

Bestie stands on the shoulders of giants.

## MIT

| Package | Copyright     |
|---------|---------------|
| bloc    | Felix Angelov |
''';

Component _credits(
  ScrollController controller,
  OSPlatformRepository platform,
) => MultiRepositoryProvider(
  providers: [
    const RepositoryProvider<CreditsDocument>.value(
      value: CreditsDocument(markdown: _markdown),
    ),
    RepositoryProvider<OSPlatformRepository>.value(value: platform),
  ],
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: AppTheme(
      data: appThemeDefault,
      child: CreditsSection(controller: controller),
    ),
  ),
);

void main() {
  late ScrollController controller;
  late _MockOSPlatformRepository platform;

  setUp(() {
    controller = ScrollController();
    addTearDown(controller.dispose);
    platform = _MockOSPlatformRepository();
    when(() => platform.copyToClipboard(any())).thenAnswer((_) async {});
  });

  test('renders the credits markdown, including tables', () async {
    await testNocterm('credits render', (tester) async {
      await tester.pumpComponent(_credits(controller, platform));

      final text = tester.terminalState.getText();
      expect(text, contains('giants'));
      expect(text, contains('MIT'));
      expect(text, contains('bloc'));
      expect(text, contains('Felix Angelov'));
    });
  });

  test('copies a finished selection to the clipboard', () async {
    await testNocterm('credits copy', (tester) async {
      await tester.pumpComponent(_credits(controller, platform));

      await tester.press(2, 0);
      await tester.sendMouseEvent(
        const MouseEvent(
          button: MouseButton.left,
          x: 9,
          y: 0,
          pressed: true,
          isMotion: true,
        ),
      );
      await tester.release(9, 0);

      verify(() => platform.copyToClipboard('CREDITS')).called(1);
    });
  });
}
