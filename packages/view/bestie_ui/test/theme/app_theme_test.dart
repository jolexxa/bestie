import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

void main() {
  group('AppThemeData', () {
    test('looks up each role by name', () {
      final theme = appThemeDefault;
      expect(theme.roleOf(ThemeRole.accent), theme.accent);
      expect(theme.roleOf(ThemeRole.info), theme.info);
      expect(theme.roleOf(ThemeRole.success), theme.success);
      expect(theme.roleOf(ThemeRole.warning), theme.warning);
      expect(theme.roleOf(ThemeRole.danger), theme.danger);
      expect(theme.roleOf(ThemeRole.special), theme.special);
    });

    test('feeds nocterm the page, its text and the cursor', () {
      for (final theme in appThemes.values) {
        final tui = theme.tui;
        expect(tui.brightness, theme.brightness, reason: theme.name);
        expect(tui.background, theme.surfaceBase);
        expect(tui.onBackground, theme.text);
        expect(tui.surface, theme.surfaceRaised);
        expect(tui.onSurface, theme.text);
        expect(tui.primary, theme.cursorBackground);
        expect(tui.onPrimary, theme.cursorText);
        expect(tui.secondary, theme.info.solid);
        expect(tui.onSecondary, theme.info.onSolid);
        expect(tui.error, theme.danger.solid);
        expect(tui.onError, theme.danger.onSolid);
        expect(tui.success, theme.success.solid);
        expect(tui.onSuccess, theme.success.onSolid);
        expect(tui.warning, theme.warning.solid);
        expect(tui.onWarning, theme.warning.onSolid);
        expect(tui.outline, theme.borderSubtle);
        expect(tui.outlineVariant, theme.border);
        expect(tui.selection, theme.surfaceSelected);
        expect(tui.onSelection, theme.text);
      }
    });

    test('derives its styling once per instance', () {
      final theme = appThemeDefault;
      expect(theme.tui, same(theme.tui));
      expect(theme.markdown, same(theme.markdown));
      expect(theme.syntax, same(theme.syntax));
      expect(theme.math, same(theme.math));
    });

    test('derives styling of its own for each theme', () {
      expect(jellyBean.syntax, isNot(same(neo.syntax)));
      expect(jellyBean.markdown, isNot(neo.markdown));
    });

    test('aliases point at their tokens', () {
      final theme = appThemeDefault;
      expect(theme.chatUser, theme.info.text);
      expect(theme.chatAssistant, theme.accent.text);
      expect(theme.chatTool, theme.textMuted);
      expect(theme.chatSystem, theme.textMuted);
      expect(theme.chatReasoning, theme.special.text);
      expect(theme.diffAddedLine, theme.success.subtle);
      expect(theme.diffAddedWord, theme.success.border);
      expect(theme.diffAddedSign, theme.success.text);
      expect(theme.diffRemovedLine, theme.danger.subtle);
      expect(theme.diffRemovedWord, theme.danger.border);
      expect(theme.diffRemovedSign, theme.danger.text);
      expect(theme.diffGutter, theme.textFaint);
      expect(theme.progressIndicator, theme.info.solid);
      expect(theme.progressTrack, theme.surfaceOverlay);
      expect(theme.scrollbarTrack, theme.borderSubtle);
      expect(theme.scrollbarGrip, theme.border);
      expect(theme.scrimText, theme.borderSubtle);
      expect(theme.cursorBackground, theme.text);
      expect(theme.cursorText, theme.surfaceBase);
      expect(theme.codeKeyword, theme.special.text);
      expect(theme.codeType, theme.info.text);
      expect(theme.codeNumber, theme.warning.text);
    });

    test('the scrim is the page at partial alpha', () {
      final scrim = appThemeDefault.scrim;
      expect(scrim.alpha, inInclusiveRange(128, 153));
      expect(scrim.withAlpha(255), appThemeDefault.surfaceBase);
    });

    test('the gimmick themes carry their effect', () {
      expect(santa.ambient, AmbientEffect.snow);
      expect(snowglobe.ambient, AmbientEffect.snow);
      expect(neo.ambient, AmbientEffect.matrixRain);
      expect(pasture.ambient, AmbientEffect.wind);
    });

    test('every other theme is still', () {
      final moving = {santa, snowglobe, neo, pasture};
      for (final theme in appThemes.values.where(
        (theme) => !moving.contains(theme),
      )) {
        expect(theme.ambient, AmbientEffect.none, reason: theme.name);
      }
    });

    test('is keyed by display name', () {
      for (final entry in appThemes.entries) {
        expect(entry.key, entry.value.name);
      }
    });
  });

  group('AppTheme', () {
    const child = SizedBox();

    test('notifies when the theme instance changes', () {
      final before = AppTheme(data: jellyBean, child: child);
      final same = AppTheme(data: jellyBean, child: child);
      final other = AppTheme(data: neo, child: child);
      expect(same.updateShouldNotify(before), isFalse);
      expect(other.updateShouldNotify(before), isTrue);
    });

    test('hands its data to descendants', () async {
      await testNocterm('scoped', (tester) async {
        AppThemeData? captured;
        await tester.pumpComponent(
          AppTheme(
            data: neo,
            child: Builder(
              builder: (context) {
                captured = AppTheme.of(context);
                return child;
              },
            ),
          ),
        );
        expect(captured, same(neo));
      });
    });
  });
}
