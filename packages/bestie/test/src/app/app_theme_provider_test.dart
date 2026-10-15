import 'dart:io';

import 'package:bestie/src/app/app_theme_provider.dart';
import 'package:bestie_config/bestie_config.dart';
import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:blocterm/blocterm.dart';
import 'package:config_repository/config_repository.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// Captures the resolved theme name visible from the child's context.
class _Capture extends StatelessComponent {
  const _Capture({required this.onBuild});
  final void Function(String themeName) onBuild;

  @override
  Component build(BuildContext context) {
    onBuild(AppTheme.of(context).name);
    return const SizedBox();
  }
}

/// Captures the markdown styles visible from the child's context.
class _CaptureStyles extends StatelessComponent {
  const _CaptureStyles({required this.onBuild});
  final void Function(MarkdownStyles styles) onBuild;

  @override
  Component build(BuildContext context) {
    onBuild(MarkdownScope.of(context));
    return const SizedBox();
  }
}

final class _Setup {
  _Setup(Directory tmp)
    : repo = ConfigRepository(
        dataSource: ConfigDataSource(configFile: '${tmp.path}/bestie.json')
          ..load(),
      ),
      keys = AppConfigKeys.defaults(
        defaultTheme: appThemeDefault.name,
        availableThemes: appThemes.keys.toList(),
      ) {
    useCase = ConfigUseCase(repo);
  }

  final ConfigRepository repo;
  final AppConfigKeys keys;
  late final ConfigUseCase useCase;
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('app_theme_provider_test_');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  test(
    'initial build resolves the default theme when no override is set',
    () async {
      final s = _Setup(tmp);
      addTearDown(s.useCase.dispose);

      await testNocterm('default theme', (tester) async {
        String? captured;
        await tester.pumpComponent(
          MultiRepositoryProvider(
            providers: [
              RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
              RepositoryProvider<AppConfigKeys>.value(value: s.keys),
            ],
            child: AppThemeProvider(
              child: _Capture(onBuild: (name) => captured = name),
            ),
          ),
        );
        expect(captured, appThemeDefault.name);
      });
    },
  );

  test(
    'flipping the theme name rebuilds the child with the new theme',
    () async {
      final s = _Setup(tmp);
      addTearDown(s.useCase.dispose);

      await testNocterm('flip theme', (tester) async {
        final captured = <String>[];
        await tester.pumpComponent(
          MultiRepositoryProvider(
            providers: [
              RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
              RepositoryProvider<AppConfigKeys>.value(value: s.keys),
            ],
            child: AppThemeProvider(
              child: _Capture(onBuild: captured.add),
            ),
          ),
        );
        expect(captured.last, appThemeDefault.name);

        s.useCase.update(
          s.keys.themeName.global,
          const ConfigEdit.set('Hot Cocoa'),
        );
        // Drain the broadcast-stream microtask, then pump one frame.
        await Future<void>.delayed(Duration.zero);
        await tester.pump();

        expect(captured.last, 'Hot Cocoa');
      });
    },
  );

  test('unknown theme name falls back to the default', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('unknown theme falls back', (tester) async {
      String? captured;
      s.repo.commit({
        s.keys.themeName.global: const ConfigEdit.set('Nonexistent Theme Name'),
      });

      await tester.pumpComponent(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
            RepositoryProvider<AppConfigKeys>.value(value: s.keys),
          ],
          child: AppThemeProvider(
            child: _Capture(onBuild: (name) => captured = name),
          ),
        ),
      );

      expect(captured, appThemeDefault.name);
    });
  });

  test('provides the math styling of the active theme by default', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('default math colors', (tester) async {
      MathTheme? captured;
      await tester.pumpComponent(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
            RepositoryProvider<AppConfigKeys>.value(value: s.keys),
          ],
          child: AppThemeProvider(
            child: _CaptureStyles(onBuild: (styles) => captured = styles.math),
          ),
        ),
      );

      expect(
        captured,
        appThemeDefault.math,
      );
    });
  });

  test('turning math colors off stops painting equations', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('math colors off', (tester) async {
      final captured = <MathTheme>[];
      await tester.pumpComponent(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
            RepositoryProvider<AppConfigKeys>.value(value: s.keys),
          ],
          child: AppThemeProvider(
            child: _CaptureStyles(
              onBuild: (styles) => captured.add(styles.math),
            ),
          ),
        ),
      );
      expect(captured.last.isPlain, isFalse);

      s.useCase.update(s.keys.mathColors.global, const ConfigEdit.set(false));
      // Drain the broadcast-stream microtask, then pump one frame.
      await Future<void>.delayed(Duration.zero);
      await tester.pump();

      expect(captured.last, same(MathTheme.none));
    });
  });

  test('stops following config once it is unmounted', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('unmount', (tester) async {
      final captured = <String>[];
      Component hosting(Component child) => MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
          RepositoryProvider<AppConfigKeys>.value(value: s.keys),
        ],
        child: child,
      );

      await tester.pumpComponent(
        hosting(AppThemeProvider(child: _Capture(onBuild: captured.add))),
      );
      expect(captured.last, appThemeDefault.name);

      // Swap the provider out so it unmounts while the config it was watching
      // outlives it.
      await tester.pumpComponent(hosting(const SizedBox()));
      final builds = captured.length;

      s.useCase.update(
        s.keys.themeName.global,
        const ConfigEdit.set('Hot Cocoa'),
      );
      await Future<void>.delayed(Duration.zero);
      await tester.pump();

      // A subscription that outlived the state would call setState on it.
      expect(captured, hasLength(builds));
    });
  });

  test('provides the markdown and code styling of the active theme', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('default prose styling', (tester) async {
      MarkdownStyles? captured;
      await tester.pumpComponent(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
            RepositoryProvider<AppConfigKeys>.value(value: s.keys),
          ],
          child: AppThemeProvider(
            child: _CaptureStyles(onBuild: (styles) => captured = styles),
          ),
        ),
      );

      expect(captured?.markdown, same(appThemeDefault.markdown));
      expect(captured?.highlight, same(appThemeDefault.syntax));
    });
  });

  test('keeps one styling instance across a rebuild', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('stable styling', (tester) async {
      final captured = <MarkdownStyles>[];
      await tester.pumpComponent(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
            RepositoryProvider<AppConfigKeys>.value(value: s.keys),
          ],
          child: AppThemeProvider(child: _CaptureStyles(onBuild: captured.add)),
        ),
      );

      // A rebuild that leaves the theme alone: the math toggle.
      s.useCase.update(s.keys.mathColors.global, const ConfigEdit.set(false));
      await Future<void>.delayed(Duration.zero);
      await tester.pump();

      expect(captured, hasLength(2));
      expect(captured.last.markdown, same(captured.first.markdown));
      expect(captured.last.highlight, same(captured.first.highlight));
    });
  });

  test('markdown and code styling follow a theme change', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('prose follows theme', (tester) async {
      final captured = <MarkdownStyles>[];
      await tester.pumpComponent(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
            RepositoryProvider<AppConfigKeys>.value(value: s.keys),
          ],
          child: AppThemeProvider(child: _CaptureStyles(onBuild: captured.add)),
        ),
      );

      s.useCase.update(
        s.keys.themeName.global,
        const ConfigEdit.set('Hot Cocoa'),
      );
      // Drain the broadcast-stream microtask, then pump one frame.
      await Future<void>.delayed(Duration.zero);
      await tester.pump();

      final hotCocoa = appThemes['Hot Cocoa']!;
      expect(captured.last.markdown, same(hotCocoa.markdown));
      expect(captured.last.highlight, same(hotCocoa.syntax));
    });
  });

  test('math styling follows a theme change', () async {
    final s = _Setup(tmp);
    addTearDown(s.useCase.dispose);

    await testNocterm('math follows theme', (tester) async {
      final captured = <MathTheme>[];
      await tester.pumpComponent(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ConfigUseCase>.value(value: s.useCase),
            RepositoryProvider<AppConfigKeys>.value(value: s.keys),
          ],
          child: AppThemeProvider(
            child: _CaptureStyles(
              onBuild: (styles) => captured.add(styles.math),
            ),
          ),
        ),
      );
      expect(captured.last, appThemeDefault.math);

      s.useCase.update(
        s.keys.themeName.global,
        const ConfigEdit.set('Hot Cocoa'),
      );
      // Drain the broadcast-stream microtask, then pump one frame.
      await Future<void>.delayed(Duration.zero);
      await tester.pump();

      expect(captured.last, appThemes['Hot Cocoa']!.math);
    });
  });
}
