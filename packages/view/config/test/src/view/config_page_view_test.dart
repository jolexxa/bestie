import 'dart:async';

import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:bestie_provider_use_case/bestie_provider_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../config_stub.dart';
import 'view_harness.dart';

class _MockOSPlatform extends Mock implements OSPlatform {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

class _MockProviderUseCase extends Mock implements ProviderUseCase {}

ConfigKey<double> _numeric(String id, String label) => ConfigKey<double>(
  id: id,
  path: [id],
  codec: ConfigCodecs.doubles,
  defaultValue: () => 0.7,
  field: NumericField<double>(
    label: label,
    description: '$label, from 0 to 2',
    min: 0,
    max: 2,
    step: 0.1,
  ),
);

final ConfigKey<double> _temperature = _numeric('temperature', 'Temperature');
final ConfigKey<double> _topP = _numeric('top_p', 'Top P');

final _effects = ConfigKey<bool>(
  id: 'effects',
  path: const ['effects'],
  codec: ConfigCodecs.booleans,
  defaultValue: () => true,
  field: const BoolField(label: 'Effects', description: 'Animated overlays.'),
);

final _prompt = ConfigKey<String>(
  id: 'prompt',
  path: const ['prompt'],
  codec: ConfigCodecs.strings,
  defaultValue: () => '',
  field: const OpaqueField<String>(
    label: 'Prompt',
    description: 'What the agent is told.',
    maxLines: 3,
  ),
);

ConfigLayout _layout({
  String initialPageId = 'model',
  List<ConfigPage> extra = const [],
}) => ConfigLayout(
  initialPageId: initialPageId,
  pages: [
    ConfigParamPage(
      id: 'model',
      label: 'Model',
      sections: [
        ConfigSection(
          heading: 'Model',
          addresses: [_temperature.global, _effects.global],
        ),
      ],
    ),
    ConfigParamPage(
      id: 'agent',
      label: 'Agent',
      sections: [
        ConfigSection(heading: 'Sampling', addresses: [_topP.global]),
        ConfigSection(heading: 'Prompt', addresses: [_prompt.global]),
      ],
    ),
    const ConfigParamPage(id: 'none', label: 'None', sections: []),
    const ConfigParamPage(
      id: 'blank',
      label: 'Blank',
      sections: [
        ConfigSection(heading: 'One', addresses: []),
        ConfigSection(heading: 'Two', addresses: []),
      ],
    ),
    ConfigInfoPage(
      id: 'info',
      label: 'Info',
      rowCount: (entryCount) => infoSelectableCount(toolCount: entryCount),
      visualIndex: (rowIndex, entryCount) =>
          infoVisualIndexFor(rowIndex, toolCount: entryCount),
    ),
    const ConfigDocumentPage(id: 'credits', label: 'Credits'),
    ...extra,
  ],
);

const _missingPages = <ConfigPage>[
  ConfigDocumentPage(id: 'info', label: 'Info'),
  ConfigDocumentPage(id: 'credits', label: 'Credits'),
];

void main() {
  late StubbedConfig config;
  late MockConfigUseCase useCase;
  late _MockOSPlatform platform;
  late _MockOSPlatformRepository platformRepository;
  late _MockProviderUseCase provider;
  late StreamController<CreditsResult> credits;
  late int closes;

  setUpAll(registerConfigFallbacks);

  setUp(() {
    config = StubbedConfig();
    useCase = config.useCase;
    platform = _MockOSPlatform();
    when(() => platform.os).thenReturn(OSKind.macos);
    when(() => platform.architecture).thenReturn(OSArchitecture.macosArm64);
    when(() => platform.configFile).thenReturn('~/.bestie/bestie.json');
    platformRepository = _MockOSPlatformRepository();
    when(
      () => platformRepository.copyToClipboard(any()),
    ).thenAnswer((_) async {});
    provider = _MockProviderUseCase();
    credits = StreamController<CreditsResult>.broadcast();
    when(() => provider.status).thenReturn(const ProviderStatusUnconfigured());
    when(() => provider.lastCredits).thenReturn(null);
    when(() => provider.creditsStream).thenAnswer((_) => credits.stream);
    closes = 0;
  });

  tearDown(() async {
    await credits.close();
    await config.dispose();
  });

  ConfigCubit cubitFor(ConfigLayout layout) {
    final cubit = ConfigCubit(
      configUseCase: useCase,
      layout: layout,
      toolCount: 0,
    )..onCloseRequested = () => closes++;
    addTearDown(cubit.close);
    return cubit;
  }

  Component page(ConfigCubit cubit) => MultiRepositoryProvider(
    providers: [
      RepositoryProvider<OSPlatform>.value(value: platform),
      RepositoryProvider<OSPlatformRepository>.value(value: platformRepository),
      RepositoryProvider<ToolDefinitions>.value(value: ToolDefinitions()),
      const RepositoryProvider<AppInfo>.value(
        value: AppInfo(version: '1.2.3', description: 'A terminal bestie.'),
      ),
      RepositoryProvider<ProviderUseCase>.value(value: provider),
      const RepositoryProvider<CreditsDocument>.value(
        value: CreditsDocument(markdown: '# Credits\n\nThanks, everyone.'),
      ),
    ],
    child: themed(
      SizeClassProvider(
        child: BlocProvider<ConfigCubit>.value(
          value: cubit,
          child: const ConfigPageView(),
        ),
      ),
    ),
  );

  Future<void> key(
    NoctermTester tester,
    LogicalKey logicalKey, {
    bool shift = false,
    bool ctrl = false,
  }) async {
    await tester.sendKeyEvent(
      KeyboardEvent(
        logicalKey: logicalKey,
        modifiers: ModifierKeys(shift: shift, ctrl: ctrl),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await tester.pump();
  }

  Future<void> settle(NoctermTester tester) async {
    await Future<void>.delayed(Duration.zero);
    await tester.pump();
  }

  const size = Size(80, 20);

  test("draws the pages beside the selected page's settings", () async {
    await testNocterm('config page', size: size, (tester) async {
      await tester.pumpComponent(page(cubitFor(_layout())));
      await expectGolden(tester, 'config_page');
    });
  });

  test('draws a page of several sections under their headings', () async {
    await testNocterm('config page sections', size: size, (tester) async {
      await tester.pumpComponent(
        page(cubitFor(_layout(initialPageId: 'agent'))),
      );
      await expectGolden(tester, 'config_page_sections');
    });
  });

  group('browsing', () {
    test('arrows move the selection and adjust its value', () async {
      await testNocterm('config page nav', size: size, (tester) async {
        final cubit = cubitFor(_layout());
        await tester.pumpComponent(page(cubit));

        await key(tester, LogicalKey.arrowRight);
        verify(
          () => useCase.updateBase(
            _temperature.global,
            any(that: setsTo(closeTo(0.8, 1e-9))),
          ),
        ).called(1);
        expect(screenText(tester), contains('0.8'));
        await key(tester, LogicalKey.arrowLeft);
        verify(
          () => useCase.updateBase(
            _temperature.global,
            any(that: setsTo(closeTo(0.7, 1e-9))),
          ),
        ).called(1);

        await key(tester, LogicalKey.arrowDown);
        expect(cubit.state.selectedIndex, 1);
        await key(tester, LogicalKey.arrowUp);
        expect(cubit.state.selectedIndex, 0);
      });
    });

    test('R puts a chosen value back to its default', () async {
      await testNocterm('config page reset', size: size, (tester) async {
        await tester.pumpComponent(page(cubitFor(_layout())));
        await key(tester, LogicalKey.arrowRight);
        await key(tester, LogicalKey.keyR);
        verify(
          () => useCase.updateBase(
            _temperature.global,
            any(that: isA<ClearConfigValue<Object?>>()),
          ),
        ).called(1);
        expect(screenText(tester), contains('0.7'));
      });
    });

    test('Tab and Shift+Tab step through the pages', () async {
      await testNocterm('config page tabs', size: size, (tester) async {
        final cubit = cubitFor(_layout());
        await tester.pumpComponent(page(cubit));

        await key(tester, LogicalKey.tab);
        expect(cubit.state.data.selectedPageId, 'agent');
        await key(tester, LogicalKey.tab, shift: true);
        expect(cubit.state.data.selectedPageId, 'model');
      });
    });

    test('Esc asks to close', () async {
      await testNocterm('config page close', size: size, (tester) async {
        await tester.pumpComponent(page(cubitFor(_layout())));
        await key(tester, LogicalKey.escape);
        expect(closes, 1);
      });
    });

    test("the top bar's pill asks to close", () async {
      await testNocterm('config page pill', size: size, (tester) async {
        await tester.pumpComponent(page(cubitFor(_layout())));
        final pill = screenText(tester).split('\n').first.indexOf('Config');
        await tester.tap(pill, 0);
        expect(closes, 1);
      });
    });

    test("a click on a page's tab opens it", () async {
      await testNocterm('config page tab click', size: size, (tester) async {
        final cubit = cubitFor(_layout());
        await tester.pumpComponent(page(cubit));
        final rows = screenText(tester).split('\n');
        final agent = rows.indexWhere((row) => row.contains('Agent'));

        await tester.tap(rows[agent].indexOf('Agent'), agent);
        await settle(tester);
        expect(cubit.state.data.selectedPageId, 'agent');

        await tester.tap(rows[agent].indexOf('Agent'), agent);
        await settle(tester);
        expect(cubit.state.data.selectedPageId, 'agent');
      });
    });

    test('a click selects a row, a double click edits it', () async {
      await testNocterm('config page row click', size: size, (tester) async {
        final cubit = cubitFor(_layout());
        await tester.pumpComponent(page(cubit));
        int rowOf(String label) => screenText(
          tester,
        ).split('\n').indexWhere((row) => row.contains(label));

        await tester.tap(30, rowOf('Effects'));
        await settle(tester);
        expect(cubit.state.selectedIndex, 1);

        await tester.tap(30, rowOf('Effects'));
        await tester.tap(30, rowOf('Effects'));
        await settle(tester);
        expect(cubit.state.editing, isFalse);

        await tester.tap(30, rowOf('Temperature'));
        await tester.tap(30, rowOf('Temperature'));
        await settle(tester);
        expect(cubit.state.selectedIndex, 0);
        expect(cubit.state.editing, isTrue);
      });
    });

    test('a page of sections selects and edits under its headings', () async {
      await testNocterm('config page section click', size: size, (
        tester,
      ) async {
        final cubit = cubitFor(_layout(initialPageId: 'agent'));
        await tester.pumpComponent(page(cubit));
        int rowOf(String label) => screenText(
          tester,
        ).split('\n').indexWhere((row) => row.contains(label));

        await key(tester, LogicalKey.arrowDown);
        expect(cubit.state.selectedIndex, 1);
        await tester.tap(30, rowOf('Top P'));
        await settle(tester);
        expect(cubit.state.selectedIndex, 0);

        await tester.tap(30, rowOf('What the agent is told'));
        await tester.tap(30, rowOf('What the agent is told'));
        await settle(tester);
        expect(cubit.state.selectedIndex, 1);
        expect(cubit.state.editing, isTrue);
      });
    });
  });

  group('editing', () {
    test(
      'Enter edits a value from what it holds and Enter keeps the typing',
      () async {
        await testNocterm('config page edit', size: size, (tester) async {
          final cubit = cubitFor(_layout());
          await tester.pumpComponent(page(cubit));

          await key(tester, LogicalKey.enter);
          expect(cubit.state.editing, isTrue);
          expect(screenText(tester), contains('0.7'));

          await tester.sendBackspace();
          await tester.enterText('9');
          await key(tester, LogicalKey.enter);
          expect(cubit.state.editing, isFalse);
          verify(
            () => useCase.applyText(_temperature.global, '0.9'),
          ).called(1);
        });
      },
    );

    test('Esc cancels the typing and leaves the value', () async {
      await testNocterm('config page cancel', size: size, (tester) async {
        final cubit = cubitFor(_layout());
        await tester.pumpComponent(page(cubit));

        await key(tester, LogicalKey.enter);
        await tester.enterText('5');
        await key(tester, LogicalKey.escape);
        expect(cubit.state.editing, isFalse);
        expect(closes, 0);
        verifyNever(() => useCase.applyText(any(), any()));
        verifyNever(() => useCase.updateBase(any(), any()));
      });
    });

    test('Ctrl+N breaks a line where the cursor is', () async {
      await testNocterm('config page newline', size: size, (tester) async {
        final cubit = cubitFor(_layout(initialPageId: 'agent'));
        await tester.pumpComponent(page(cubit));
        await key(tester, LogicalKey.arrowDown);
        await key(tester, LogicalKey.enter);

        await tester.enterText('be kind');
        await key(tester, LogicalKey.keyN, ctrl: true);
        await tester.enterText('be brief');
        await expectGolden(tester, 'config_page_multi_line_edit');
      });
    });

    test('a value with no editor of its own offers no Enter', () async {
      await testNocterm('config page no edit', size: size, (tester) async {
        final cubit = cubitFor(_layout());
        await tester.pumpComponent(page(cubit));
        await key(tester, LogicalKey.arrowDown);

        await key(tester, LogicalKey.enter);
        expect(cubit.state.editing, isFalse);
      });
    });
  });

  test('a page with nothing on it says so', () async {
    for (final id in ['none', 'blank']) {
      await testNocterm('config page empty', size: size, (tester) async {
        await tester.pumpComponent(page(cubitFor(_layout(initialPageId: id))));
        expect(screenText(tester), contains('No parameters.'));
      });
    }
  });

  test('the info page moves its selection past its headings', () async {
    await testNocterm('config page info', size: const Size(80, 12), (
      tester,
    ) async {
      final cubit = cubitFor(_layout(initialPageId: 'info'));
      await tester.pumpComponent(page(cubit));
      for (var step = 0; step < 5; step++) {
        await key(tester, LogicalKey.arrowDown);
      }
      expect(cubit.state.selectedIndex, 5);
      expect(screenText(tester), contains('~/.bestie/bestie.json'));
    });
  });

  test('the credits page scrolls with the arrows', () async {
    await testNocterm('config page credits', size: size, (tester) async {
      final cubit = cubitFor(_layout(initialPageId: 'credits'));
      await tester.pumpComponent(page(cubit));
      expect(screenText(tester), contains('Thanks, everyone.'));

      await key(tester, LogicalKey.arrowDown);
      await key(tester, LogicalKey.arrowUp);
      expect(cubit.state.selectedIndex, 0);
      expect(screenText(tester), contains('Thanks, everyone.'));
    });
  });

  test('a document page with no renderer is a mistake', () async {
    final cubit = cubitFor(
      _layout(
        initialPageId: 'mystery',
        extra: const [ConfigDocumentPage(id: 'mystery', label: 'Mystery')],
      ),
    );
    final errors = <Object>[];
    final previous = NoctermError.onError;
    NoctermError.onError = (details) => errors.add(details.exception);
    addTearDown(() => NoctermError.onError = previous);

    await testNocterm('config page mystery', size: size, (tester) async {
      await tester.pumpComponent(page(cubit));
    });
    expect(errors, [isA<StateError>()]);
  });

  test(
    'a page that went missing draws nothing and ignores tab clicks',
    () async {
      await testNocterm('config page missing', size: size, (tester) async {
        final cubit = cubitFor(
          const ConfigLayout(initialPageId: 'gone', pages: _missingPages),
        );
        await tester.pumpComponent(page(cubit));
        final rows = screenText(tester).split('\n');
        final info = rows.indexWhere((row) => row.contains('Info'));

        await tester.tap(rows[info].indexOf('Info'), info);
        await settle(tester);
        expect(cubit.state.data.selectedPageId, 'gone');
      });
    },
  );

  test('lets go of the cubit when it leaves the screen', () async {
    await testNocterm('config page dispose', size: size, (tester) async {
      final cubit = cubitFor(_layout());
      await tester.pumpComponent(page(cubit));
      expect(cubit.onCursorMoved, isNotNull);

      await tester.pumpComponent(const SizedBox());
      expect(cubit.onCursorMoved, isNull);
      expect(cubit.onPageChanged, isNull);
    });
  });
}
