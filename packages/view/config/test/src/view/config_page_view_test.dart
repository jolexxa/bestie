import 'dart:async';

import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:blocterm/blocterm.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:platform_repository/platform_repository.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_repository/provider_repository.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../config_stub.dart';
import 'view_harness.dart';

class _MockOSPlatform extends Mock implements OSPlatform {}

class _MockOSPlatformRepository extends Mock implements OSPlatformRepository {}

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
  late MockProviderUseCase provider;
  late StreamController<CreditsResult> credits;
  late int closes;

  setUpAll(() {
    registerConfigFallbacks();
    registerFallbackValue(OpenAiEndpointPreset.custom);
    registerFallbackValue(const OpenAiEndpointDraft());
  });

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
    provider = mockProviders();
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

  ConfigCubit cubitFor(
    ConfigLayout layout, {
    ProviderUseCase? providers,
    ValueStream<ToolDefinitions>? availableTools,
  }) {
    when(() => useCase.readMap(any())).thenReturn(const {});
    final cubit = ConfigCubit(
      configUseCase: useCase,
      layout: layout,
      editors: {accounts.id: providers ?? provider},
      availableTools: availableTools ?? toolUpdates(),
    )..onCloseRequested = () => closes++;
    addTearDown(cubit.close);
    return cubit;
  }

  Component page(
    ConfigCubit cubit, {
    ProviderUseCase? providers,
  }) => MultiRepositoryProvider(
    providers: [
      RepositoryProvider<OSPlatform>.value(value: platform),
      RepositoryProvider<OSPlatformRepository>.value(value: platformRepository),
      const RepositoryProvider<AppInfo>.value(
        value: AppInfo(version: '1.2.3', description: 'A terminal bestie.'),
      ),
      RepositoryProvider<ProviderUseCase>.value(value: providers ?? provider),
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
    test(
      'App stages, saves and resets voice and speed independently',
      () async {
        final schema = buildConfigSchema(
          defaultSystemPrompt: '',
          defaultTheme: 'Jelly Bean',
          availableThemes: const ['Jelly Bean', 'Neo'],
        );
        final session = SessionConfigStub();
        addTearDown(session.dispose);
        final voice = schema.keys.chat.voice;
        final speed = schema.keys.chat.speechSpeed;
        final cubit = ConfigCubit(
          configUseCase: session.useCase,
          layout: ConfigLayout(
            initialPageId: 'app',
            pages: [schema.layout.pageById('app')!],
          ),
          editors: const {},
          availableTools: toolUpdates(),
        )..openSession();
        addTearDown(cubit.close);

        await testNocterm('speech preference', size: size, (tester) async {
          await tester.pumpComponent(page(cubit));
          for (var i = 0; i < 5; i++) {
            await key(tester, LogicalKey.arrowDown);
          }
          expect(cubit.state.selectedAddress, voice.global);
          expect(screenText(tester), contains('SPEECH'));
          expect(screenText(tester), contains('Voice'));
          expect(screenText(tester), contains('Tilly'));

          await key(tester, LogicalKey.arrowLeft);
          expect(screenText(tester), contains('The Thing Under the Stairs'));
          expect(session.store.user.read(voice.path), isNull);
          await key(tester, LogicalKey.arrowDown);
          expect(cubit.state.selectedAddress, speed.global);
          expect(screenText(tester), contains('Speaking speed'));
          expect(screenText(tester), contains('1×'));
          await key(tester, LogicalKey.arrowLeft);
          expect(screenText(tester), contains('0.75×'));
          await key(tester, LogicalKey.arrowRight);
          await key(tester, LogicalKey.arrowRight);
          expect(screenText(tester), contains('1.25×'));
          expect(session.store.user.read(speed.path), isNull);
          cubit.closeSession();
          expect(session.store.user.read(['speech', 'speed']), 1.25);
          expect(
            session.store.user.read(['speech', 'voice']),
            'theThingUnderTheStairs',
          );

          cubit.openSession();
          await settle(tester);
          expect(screenText(tester), contains('The Thing Under the Stairs'));
          expect(screenText(tester), contains('1.25×'));
          await key(tester, LogicalKey.keyR);
          expect(screenText(tester), contains('1×'));
          expect(screenText(tester), contains('The Thing Under the Stairs'));
          cubit.closeSession();
          expect(session.store.user.read(speed.path), isNull);
          expect(session.store.user.read(voice.path), 'theThingUnderTheStairs');

          cubit.openSession();
          await settle(tester);
          await key(tester, LogicalKey.arrowUp);
          await key(tester, LogicalKey.keyR);
          expect(screenText(tester), contains('Tilly'));
          cubit.closeSession();
          expect(session.store.user.read(voice.path), isNull);
        });
      },
    );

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

  test('Info redraws its tools while open', () async {
    final updates = toolUpdates();
    final cubit = cubitFor(
      _layout(initialPageId: 'info'),
      availableTools: updates.stream,
    );
    await testNocterm('tool changes', size: const Size(90, 42), (tester) async {
      await tester.pumpComponent(page(cubit));
      expect(screenText(tester), isNot(contains('view_image')));
      updates.add(ToolDefinitions(const [imageTool]));
      await settle(tester);
      expect(screenText(tester), contains('view_image'));
      updates.add(ToolDefinitions());
      await settle(tester);
      expect(screenText(tester), isNot(contains('view_image')));
    });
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

  test(
    'opens a collection beside settings and edits a masked header',
    () async {
      final headers = ConfigKey<ConfigMap>(
        id: 'headers',
        path: const ['headers'],
        codec: ConfigCodecs.maps,
        defaultValue: () => {},
        field: const KeyValueField(
          label: 'Headers',
          description: '',
        ),
      );
      final section = ConfigCollectionSection(
        heading: 'Connections',
        collection: accounts.collection,
        entryLabel: 'connection',
        addLabel: 'Add connection',
        addDescription: '',
        fields: [_effects, headers],
      );
      when(() => provider.createDraft()).thenAnswer((_) => ConfigEntryDraft());
      final cubit = cubitFor(
        ConfigLayout(
          initialPageId: 'settings',
          pages: [
            ConfigParamPage(
              id: 'settings',
              label: 'Settings',
              sections: [
                ConfigSection(
                  heading: 'Defaults',
                  addresses: [_temperature.global],
                ),
                section,
              ],
            ),
          ],
        ),
      );
      await testNocterm('mixed settings', size: size, (tester) async {
        await tester.pumpComponent(page(cubit));
        final row = screenText(tester)
            .split('\n')
            .lastIndexWhere(
              (line) => line.contains('Connections'),
            );
        expect(row, greaterThanOrEqualTo(0));
        await tester.tap(30, row);
        await tester.tap(30, row);
        await settle(tester);
        expect(screenText(tester), contains('Add connection'));
        await key(tester, LogicalKey.enter);
        await key(tester, LogicalKey.arrowLeft);
        expect(cubit.collectionState!.data.draft!.read(_effects), isFalse);
        await key(tester, LogicalKey.arrowRight);
        expect(cubit.collectionState!.data.draft!.read(_effects), isTrue);
        await key(tester, LogicalKey.arrowDown);
        await key(tester, LogicalKey.enter);
        await key(tester, LogicalKey.enter);
        await tester.enterText('Token=private');
        await settle(tester);
        expect(screenText(tester), isNot(contains('private')));
        await key(tester, LogicalKey.enter);
        expect(cubit.collectionState!.data.draft!.read(headers), {
          'Token': 'private',
        });
        expect(screenText(tester), isNot(contains('private')));
      });
    },
  );

  group('providers', () {
    final roster = ProviderConfigSnapshot([
      const ProviderConfigEntry(
        id: 'local',
        displayName: 'Local',
        kind: ProviderEditorKind.local,
        availability: ProviderReady(),
      ),
      const ProviderConfigEntry(
        id: 'openrouter',
        displayName: 'OpenRouter',
        kind: ProviderEditorKind.openRouter,
        availability: ProviderNotSetUp(
          ProviderAuthFailed('missing key'),
        ),
      ),
      ProviderConfigEntry(
        id: 'alpha',
        displayName: 'Alpha',
        kind: ProviderEditorKind.genericEndpoint,
        availability: const ProviderReady(),
        baseUrl: Uri.parse('https://alpha.test/v1'),
        hasApiKey: true,
      ),
    ]);

    ConfigLayout providersLayout() => ConfigLayout(
      initialPageId: 'providers',
      pages: [
        providersPage,
        ConfigParamPage(
          id: 'model',
          label: 'Model',
          sections: [
            ConfigSection(
              heading: 'Model',
              addresses: [_temperature.global],
            ),
          ],
        ),
      ],
    );

    test('shows an error if a provider disappeared before opening', () async {
      final providers = mockProviders(roster);
      when(() => providers.loadDraft('alpha')).thenReturn(null);
      final cubit = cubitFor(providersLayout(), providers: providers);
      await testNocterm('missing provider', size: size, (tester) async {
        await tester.pumpComponent(page(cubit, providers: providers));
        cubit
          ..moveSelection(2)
          ..activateCollection();
        await settle(tester);
        expect(screenText(tester), contains('no longer available'));
      });
    });

    test('renders roster, generic fields, and fixed API-key details', () async {
      final providers = mockProviders(roster);
      when(() => providers.loadDraft('alpha')).thenReturn(
        endpointDraft(
          id: 'alpha',
          baseUrl: 'https://alpha.test/v1',
          apiKey: 'do-not-render',
        ),
      );
      final cubit = cubitFor(providersLayout(), providers: providers);
      await testNocterm('provider roster', size: size, (tester) async {
        await tester.pumpComponent(page(cubit, providers: providers));
        expect(screenText(tester), contains('Local models'));
        expect(screenText(tester), contains('API key needed'));
        expect(screenText(tester), contains('Add OpenAI-compatible endpoint'));

        cubit
          ..moveSelection(2)
          ..activateCollection();
        await settle(tester);
        expect(screenText(tester), contains('Endpoint URL'));
        expect(screenText(tester), contains('https://alpha.test/v1'));
        expect(screenText(tester), contains('API key (optional)'));
        expect(screenText(tester), contains('••••••••'));
        expect(screenText(tester), isNot(contains('do-not-render')));
        expect(screenText(tester), isNot(contains('Save endpoint')));
        await key(tester, LogicalKey.arrowDown);
        await key(tester, LogicalKey.enter);
        expect(screenText(tester), isNot(contains('do-not-render')));
        await key(tester, LogicalKey.escape);

        cubit.requestClose();
        cubit
          ..moveSelection(1 - cubit.collectionState!.data.selectedIndex)
          ..activateCollection();
        await settle(tester);
        expect(screenText(tester), contains('OpenRouter API key'));
        expect(screenText(tester), contains('Choose model'));
        await key(tester, LogicalKey.enter);
        expect(cubit.collectionState!.editing, isTrue);
        when(useCase.endSession).thenReturn(ConfigCommitFailed.readOnly);
        cubit.closeSession();
        await settle(tester);
        expect(cubit.collectionState!.editing, isFalse);
        expect(screenText(tester), contains('Settings are read-only.'));
      });
    });

    for (final preset in openAiEndpointPresets) {
      test(
        'opening ${preset.displayName} only previews its defaults',
        () async {
          final providers = mockProviders(roster);
          final cubit = cubitFor(providersLayout(), providers: providers);
          await testNocterm('preview preset', size: const Size(132, 28), (
            tester,
          ) async {
            await tester.pumpComponent(page(cubit, providers: providers));
            for (final _ in roster.entries) {
              await key(tester, LogicalKey.arrowDown);
            }
            await key(tester, LogicalKey.enter);
            expect(screenText(tester), contains(preset.displayName));
            for (var i = 0; i < openAiEndpointPresets.indexOf(preset); i++) {
              await key(tester, LogicalKey.arrowDown);
            }
            await key(tester, LogicalKey.enter);
            expect(screenText(tester), contains('Endpoint URL'));
            if (preset.baseUrl case final url?) {
              expect(screenText(tester), contains(url));
            }
            verifyNever(
              () => providers.saveDraft(any()),
            );
          });
        },
      );
    }

    test('double click opens the displayed entry on its first field', () async {
      final providers = mockProviders(roster);
      when(() => providers.loadDraft('alpha')).thenReturn(
        endpointDraft(id: 'alpha', baseUrl: 'https://alpha.test/v1'),
      );
      final cubit = cubitFor(providersLayout(), providers: providers);
      await testNocterm('mouse entry', size: size, (tester) async {
        await tester.pumpComponent(page(cubit, providers: providers));
        final rows = screenText(tester).split('\n');
        final row = rows.indexWhere((line) => line.contains('Alpha'));
        final column = rows[row].indexOf('Alpha');
        await tester.tap(column, row);
        await tester.tap(column, row);
        await settle(tester);
        expect(cubit.collectionState?.selected.label, 'Endpoint URL');
        expect(screenText(tester), contains('https://alpha.test/v1'));
      });
    });

    test('keyboard creates a draft and edits its URL without saving', () async {
      final providers = mockProviders(roster);
      final cubit = cubitFor(providersLayout(), providers: providers);
      await testNocterm('provider keyboard draft', size: size, (tester) async {
        await tester.pumpComponent(page(cubit, providers: providers));
        cubit.moveSelection(3);
        await key(tester, LogicalKey.enter);
        expect(cubit.collectionState, isA<CollectionPresetState>());
        await key(tester, LogicalKey.enter);
        expect(cubit.collectionState, isA<CollectionDetailsState>());

        await key(tester, LogicalKey.enter);
        expect(cubit.collectionState, isA<CollectionEditingState>());
        await tester.enterText('https://new.test/v1');
        await key(tester, LogicalKey.enter);
        expect(cubit.collectionState, isA<CollectionDetailsState>());
        expect(
          cubit.collectionState!.data.draft?.read(
            providerKeys.endpoints.baseUrl,
          ),
          'https://new.test/v1',
        );
        expect(screenText(tester), contains('Save endpoint'));
        verifyNever(
          () => providers.saveDraft(any()),
        );

        await key(tester, LogicalKey.escape);
        expect(cubit.collectionState, isA<CollectionDiscardState>());
      });
    });

    test('mouse save invokes the displayed endpoint action', () async {
      final providers = mockProviders(roster);
      when(
        () => providers.saveDraft(any()),
      ).thenReturn(const ConfigEntrySaved('new'));
      final cubit = cubitFor(providersLayout(), providers: providers);
      await testNocterm('provider mouse save', size: size, (tester) async {
        await tester.pumpComponent(page(cubit, providers: providers));
        cubit
          ..moveSelection(3)
          ..activateCollection()
          ..activateCollection()
          ..activateCollection()
          ..confirmEdit('https://new.test/v1');
        await settle(tester);
        final rows = screenText(tester).split('\n');
        final saveRow = rows.indexWhere((row) => row.contains('Save endpoint'));
        expect(saveRow, greaterThanOrEqualTo(0));
        final column = rows[saveRow].indexOf('Save endpoint');

        await tester.tap(column, saveRow);
        await tester.tap(column, saveRow);
        await settle(tester);

        expect(cubit.collectionState, isA<CollectionRosterState>());
        final saved =
            verify(() => providers.saveDraft(captureAny())).captured.single
                as ConfigEntryDraft;
        expect(
          saved.read(providerKeys.endpoints.baseUrl),
          'https://new.test/v1',
        );
        expect(saved.presetId, 'custom');
      });
    });

    test('rejected URL stays in the editor for correction', () async {
      final providers = mockProviders(roster);
      final cubit = cubitFor(providersLayout(), providers: providers);
      await testNocterm('provider invalid URL', size: size, (tester) async {
        await tester.pumpComponent(page(cubit, providers: providers));
        cubit
          ..moveSelection(3)
          ..activateCollection()
          ..activateCollection();
        await key(tester, LogicalKey.enter);
        await tester.enterText('/relative');
        await key(tester, LogicalKey.enter);

        expect(cubit.collectionState!.editing, isTrue);
        expect(screenText(tester), contains('/relative'));
        expect(screenText(tester), contains('absolute URL'));
      });
    });

    test('mouse page changes use dirty confirmation too', () async {
      final providers = mockProviders(roster);
      final cubit = cubitFor(providersLayout(), providers: providers);
      await testNocterm('provider mouse page exit', size: size, (tester) async {
        await tester.pumpComponent(page(cubit, providers: providers));
        cubit
          ..moveSelection(3)
          ..activateCollection()
          ..activateCollection()
          ..activateCollection()
          ..confirmEdit('https://new.test/v1');
        await settle(tester);
        final rows = screenText(tester).split('\n');
        final modelRow = rows.indexWhere((row) => row.contains('Model'));

        await tester.tap(rows[modelRow].indexOf('Model'), modelRow);
        await settle(tester);
        expect(cubit.collectionState, isA<CollectionDiscardState>());
        expect(cubit.state.data.selectedPageId, 'providers');
      });
    });
  });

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
