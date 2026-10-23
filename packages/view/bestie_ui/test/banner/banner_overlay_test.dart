import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:nocterm/nocterm.dart' hide isEmpty;
import 'package:test/test.dart';

const _size = Size(50, 14);

Component _overlay(BannerNotifier notifier) => Provider<BannerNotifier>(
  value: notifier,
  child: AppTheme(
    data: appThemeDefault,
    child: TuiTheme(
      data: appThemeDefault.tui,
      child: const Align(
        alignment: Alignment.topRight,
        child: BannerOverlay(),
      ),
    ),
  ),
);

BannerNotification _banner(
  String message, {
  BannerStyle style = BannerStyle.normal,
  Duration duration = const Duration(seconds: 5),
}) => BannerNotification(
  message: message,
  icon: '!',
  style: style,
  duration: duration,
);

/// The colors each style should draw in.
final Map<BannerStyle, BannerPalette> _palettes = {
  BannerStyle.normal: BannerPalette.role(appThemeDefault.accent),
  BannerStyle.info: BannerPalette.role(appThemeDefault.info),
  BannerStyle.success: BannerPalette.role(appThemeDefault.success),
  BannerStyle.error: BannerPalette.role(appThemeDefault.danger),
  BannerStyle.muted: BannerPalette(
    body: appThemeDefault.surfaceOverlay,
    gutter: appThemeDefault.borderStrong,
    onBody: appThemeDefault.text,
  ),
};

/// Pumps until [done] holds, failing after [limit].
Future<void> _pumpUntil(
  NoctermTester tester,
  bool Function() done, {
  Duration limit = const Duration(seconds: 3),
}) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > limit) fail('timed out waiting');
    await tester.pump(const Duration(milliseconds: 20));
  }
}

List<String> _lines(NoctermTester tester) =>
    tester.terminalState.getText().split('\n');

/// The row [text] sits on, or -1 when it is not on screen.
int _rowOf(NoctermTester tester, String text) =>
    _lines(tester).indexWhere((line) => line.contains(text));

void main() {
  test('shows nothing until a banner comes', () async {
    final notifier = BannerNotifier();
    await testNocterm('banner idle', size: _size, (tester) async {
      await tester.pumpComponent(_overlay(notifier));
      expect(tester.terminalState.getText().trim(), isEmpty);
    });
    await notifier.dispose();
  });

  for (final style in BannerStyle.values) {
    test('draws a ${style.name} banner: the icon on its gutter, the message '
        'on its body', () async {
      final notifier = BannerNotifier();
      final palette = _palettes[style]!;
      await testNocterm('banner ${style.name}', size: _size, (tester) async {
        await tester.pumpComponent(_overlay(notifier));
        notifier.show(_banner('Copied', style: style));
        await _pumpUntil(tester, () => _rowOf(tester, 'Copied') >= 0);
        await tester.pump(const Duration(milliseconds: 200));

        final row = _rowOf(tester, 'Copied');
        final messageX = _lines(tester)[row].indexOf('Copied');
        final iconX = _lines(tester)[row].indexOf('!');
        expect(iconX, lessThan(messageX));

        final icon = tester.terminalState.getCellAt(iconX, row)!.style;
        expect(icon.color, palette.onBody);
        expect(icon.backgroundColor, palette.gutter);
        final message = tester.terminalState.getCellAt(messageX, row)!.style;
        expect(message.color, palette.onBody);
        expect(message.backgroundColor, palette.body);
        expect(
          tester.terminalState
              .getCellAt(messageX - 1, row)!
              .style
              .backgroundColor,
          palette.body,
        );
      });
      await notifier.dispose();
    });
  }

  test('keeps the three newest banners, newest at the bottom', () async {
    final notifier = BannerNotifier();
    await testNocterm('banner stack', size: _size, (tester) async {
      await tester.pumpComponent(_overlay(notifier));
      for (final message in ['First', 'Second', 'Third', 'Fourth']) {
        notifier.show(_banner(message));
      }
      await _pumpUntil(tester, () => _rowOf(tester, 'Fourth') >= 0);
      await tester.pump(const Duration(milliseconds: 200));

      expect(_rowOf(tester, 'First'), -1);
      expect(_rowOf(tester, 'Second'), lessThan(_rowOf(tester, 'Third')));
      expect(_rowOf(tester, 'Third'), lessThan(_rowOf(tester, 'Fourth')));
    });
    await notifier.dispose();
  });

  test('slides off once its time is up and gives its rows back', () async {
    final notifier = BannerNotifier();
    await testNocterm('banner done', size: _size, (tester) async {
      await tester.pumpComponent(_overlay(notifier));
      notifier.show(
        _banner('Brief', duration: const Duration(milliseconds: 10)),
      );
      await _pumpUntil(tester, () => _rowOf(tester, 'Brief') >= 0);
      await _pumpUntil(
        tester,
        () => tester.terminalState.getText().trim().isEmpty,
      );
    });
    await notifier.dispose();
  });

  test('lets go of its banners when it leaves the screen', () async {
    final notifier = BannerNotifier();
    await testNocterm('banner gone', size: _size, (tester) async {
      await tester.pumpComponent(_overlay(notifier));
      notifier.show(_banner('Bye'));
      await _pumpUntil(tester, () => _rowOf(tester, 'Bye') >= 0);
      await tester.pumpComponent(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.terminalState.getText().trim(), isEmpty);
    });
    await notifier.dispose();
  });
}
