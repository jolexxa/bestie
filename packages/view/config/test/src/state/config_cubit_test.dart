// Tests are clearer with explicit `repo.x; repo.y;` than cascades.
// ignore_for_file: cascade_invocations

import 'package:bestie_config_view/src/schema/bestie_config_keys.dart';
import 'package:bestie_config_view/src/schema/config_schema.dart';
import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:bestie_config_view/src/state/config_logic.dart';
import 'package:bestie_config_view/src/state/info_layout.dart';
import 'package:bestie_config_view/src/state/provider_config_logic.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:fireworks_use_case/fireworks_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openrouter_use_case/openrouter_use_case.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:test/test.dart';

import '../config_stub.dart';

const _defaultPrompt = 'test prompt';

const _providersLayout = ConfigLayout(
  initialPageId: 'providers',
  pages: [ConfigProvidersPage(id: 'providers', label: 'Providers')],
);

const _openRouterEntry = ProviderConfigEntry(
  id: 'openrouter',
  displayName: 'OpenRouter',
  kind: ProviderEditorKind.openRouter,
  availability: ProviderReady(),
);

ConfigCubit _buildCubit({
  required ConfigUseCase useCase,
  required ConfigLayout layout,
  int toolCount = 0,
  ProviderUseCase? providers,
  CommandOpenResult Function(CommandOpenRequest request)? onCommandRequested,
}) {
  when(() => useCase.readMap(any())).thenReturn(const {});
  return ConfigCubit(
    configUseCase: useCase,
    layout: layout,
    providers: providers ?? mockProviders(),
    openRouter: OpenRouterConfigKeys.defaults(),
    fireworks: FireworksConfigKeys.defaults(),
    toolCount: toolCount,
    onCommandRequested: onCommandRequested,
  );
}

void main() {
  late StubbedConfig config;
  late MockConfigUseCase useCase;
  late BestieConfigKeys keys;
  late ConfigLayout layout;

  setUpAll(registerConfigFallbacks);

  setUp(() {
    final schema = buildConfigSchema(
      defaultSystemPrompt: _defaultPrompt,
      defaultTheme: 'Jelly Bean',
      availableThemes: const ['Jelly Bean', 'Neo'],
    );
    keys = schema.keys;
    layout = schema.layout;
    config = StubbedConfig();
    useCase = config.useCase;
  });

  tearDown(() => config.dispose());

  test('openSession refreshes the tool count', () async {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
    );
    addTearDown(cubit.close);

    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.data.toolCount, 0);

    cubit.openSession(toolCount: 7);
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.data.toolCount, 7);
    verify(useCase.beginSession).called(1);

    cubit.closeSession();
    verify(useCase.endSession).called(1);
  });

  test('selectedPageId survives across openSession calls', () async {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
    );
    addTearDown(cubit.close);

    await Future<void>.delayed(Duration.zero);
    final initial = cubit.state.data.selectedPageId;

    // Walk forward two pages, then assert the new page sticks.
    cubit.changePage(1);
    cubit.changePage(1);
    await Future<void>.delayed(Duration.zero);

    final after = cubit.state.data.selectedPageId;
    expect(after, isNot(initial));

    // openSession (called by the router on each open) must NOT reset
    // selectedPageId — it only refreshes the tool count.
    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.data.selectedPageId, after);
    cubit.closeSession();
  });

  test('document pages disable selection; info sizes to its rows', () async {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
      toolCount: 3,
    );
    addTearDown(cubit.close);
    await Future<void>.delayed(Duration.zero);

    final pageCount = layout.pages.length;
    Future<void> goTo(String id) async {
      for (var i = 0; i < pageCount; i++) {
        if (cubit.state.data.selectedPageId == id) break;
        cubit.changePage(1);
        await Future<void>.delayed(Duration.zero);
      }
      expect(cubit.state.data.selectedPageId, id);
    }

    // Info (a selectable list) sizes selection to its runtime row count.
    await goTo('info');
    expect(cubit.state.selectionMax, infoSelectableCount(toolCount: 3) - 1);

    // Credits (a document) has nothing to select; arrows stay inert.
    await goTo('credits');
    expect(cubit.state.selectionMax, -1);
    cubit.moveSelection(1);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.selectedIndex, 0);

    cubit.closeSession();
  });

  test('app config writes through the config use case', () async {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
    );
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // Initial page is App; selected row is the theme.
    cubit.adjustValue(1);
    await Future<void>.delayed(Duration.zero);
    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    verify(
      () => useCase.updateBase(
        keys.app.themeName.global,
        any(that: setsTo('Neo')),
      ),
    ).called(1);
  });

  test('provider sampling writes through the config use case', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. Sampling follows the fixed provider settings.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(4);
    cubit.adjustValue(1);
    cubit.adjustValue(1);
    await Future<void>.delayed(Duration.zero);
    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    verify(
      () => useCase.updateBase(
        keys.chat.sampling.temperature.global,
        any(that: isA<SetConfigValue<Object?>>()),
      ),
    ).called(2);
  });

  test('provider max agents writes through the config use case', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. Max agents follows the fixed provider keys.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(3);
    cubit.adjustValue(1);
    await Future<void>.delayed(Duration.zero);
    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    verify(
      () => useCase.updateBase(
        keys.provider.maxAgents.global,
        any(that: isA<SetConfigValue<Object?>>()),
      ),
    ).called(1);
  });

  test('local context cap writes through the config use case', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. The cap follows the model folders.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(1);
    cubit.adjustValue(1);
    await Future<void>.delayed(Duration.zero);
    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    verify(
      () => useCase.updateBase(
        keys.builtInServer.contextCap.global,
        any(that: isA<SetConfigValue<Object?>>()),
      ),
    ).called(1);
  });

  test('local KV cache type writes through the config use case', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. The KV cache type follows the cap.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(2);
    cubit.adjustValue(1);
    await Future<void>.delayed(Duration.zero);
    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    verify(
      () => useCase.updateBase(
        keys.builtInServer.kvCacheType.global,
        any(that: setsTo(KvCacheType.q4_0)),
      ),
    ).called(1);
  });

  test(
    'the app page keeps the terminal settings in a section of their own',
    () {
      final page = layout.pageById('app')! as ConfigParamPage;

      expect(page.sections.map((section) => section.heading), [
        'App',
        'Terminal',
      ]);
      expect(page.sections.last.addresses, [
        keys.shell.scrollbackMb.global,
        keys.tools.inspectorHistory.global,
      ]);
    },
  );

  test('the provider page has a section for each provider with settings', () {
    final page = layout.pageById('provider')! as ConfigParamPage;

    expect(page.sections.map((section) => section.heading), [
      'Local models',
      'Built-in server',
      'Agents',
      'Sampling',
    ]);
  });

  test('opaque text config ignores inline adjust', () async {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
    );
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent. First agent row is the multi-line system prompt.
    cubit.changePage(1);
    cubit.adjustValue(1);
    await Future<void>.delayed(Duration.zero);
    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    verifyNever(() => useCase.updateBase(any(), any()));
  });

  test('cancel edit does not pin default value', () async {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
    );
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent. Begin edit enters the prompt text field, but
    // canceling should leave the inherited/default value implicit.
    cubit.changePage(1);
    cubit.beginEdit();
    await Future<void>.delayed(Duration.zero);
    cubit.cancelEdit();
    await Future<void>.delayed(Duration.zero);
    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    verify(useCase.endEditing).called(1);
    verifyNever(() => useCase.updateBase(any(), any()));
    verifyNever(() => useCase.applyText(any(), any()));
  });

  test('typing a value goes through the use case and back', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent. First agent row is the system prompt.
    cubit.changePage(1);
    cubit.beginEdit();
    await Future<void>.delayed(Duration.zero);

    verify(
      () => useCase.beginEditing(keys.chat.systemPrompt.global),
    ).called(1);

    cubit.confirmEdit('be brief');
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state, isA<BrowsingState>());
    expect(cubit.state.editError, isNull);
    verify(
      () => useCase.applyText(keys.chat.systemPrompt.global, 'be brief'),
    ).called(1);
  });

  test('a refused value keeps editing and shows why', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. The cap follows the model folders.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(1);
    cubit.beginEdit();
    await Future<void>.delayed(Duration.zero);

    when(
      () => useCase.applyText(keys.builtInServer.contextCap.global, 'plenty'),
    ).thenReturn(const ConfigTextRejected('Invalid value'));
    cubit.confirmEdit('plenty');
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state, isA<EditingState>());
    expect(cubit.state.editError, 'Invalid value');
    verifyNever(useCase.endEditing);
  });

  test('closing while editing ends the edit before closing', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);
    var closes = 0;
    cubit.onCloseRequested = () => closes++;

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    cubit.changePage(1);
    cubit.beginEdit();
    await Future<void>.delayed(Duration.zero);
    cubit.requestClose();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state, isA<BrowsingState>());
    verify(useCase.endEditing).called(1);
    expect(closes, 0);

    cubit.requestClose();
    await Future<void>.delayed(Duration.zero);
    expect(closes, 1);
  });

  test('closeSession exits text editing before reopening', () async {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
    );
    addTearDown(cubit.close);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    // App -> Agent. First agent row is the multi-line system prompt.
    cubit.changePage(1);
    cubit.beginEdit();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state, isA<EditingState>());

    cubit.closeSession();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state, isA<BrowsingState>());
    verify(useCase.endEditing).called(1);
    verify(useCase.endSession).called(1);

    cubit.openSession(toolCount: 0);
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state, isA<BrowsingState>());
    verifyNever(() => useCase.updateBase(any(), any()));
  });

  test(
    'provider handoff emits its typed request and displays rejection',
    () async {
      final providers = mockProviders(
        const ProviderConfigSnapshot(<ProviderConfigEntry>[_openRouterEntry]),
      );
      final requests = <CommandOpenRequest>[];
      final cubit = _buildCubit(
        useCase: useCase,
        layout: _providersLayout,
        providers: providers,
        onCommandRequested: (request) {
          requests.add(request);
          return const CommandOpenRejected(
            CommandOpenFailure.unavailable,
            reason: 'turn in progress',
          );
        },
      );
      addTearDown(cubit.close);
      await Future<void>.delayed(Duration.zero);

      cubit
        ..activateProvider()
        ..moveSelection(1)
        ..activateProvider();
      await Future<void>.delayed(Duration.zero);

      expect(requests.single.commandId, 'provider.select_model');
      expect(
        (requests.single.launchContext as ModelPickerLaunchContext?)
            ?.providerId,
        'openrouter',
      );
      expect(cubit.providerState.data.actionError, 'turn in progress');
      expect(cubit.providerState, isA<ProviderDetailsState>());
    },
  );

  test('dirty page change asks before leaving and discard advances', () {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: ConfigLayout(
        initialPageId: 'providers',
        pages: [
          const ConfigProvidersPage(id: 'providers', label: 'Providers'),
          ConfigParamPage(
            id: 'model',
            label: 'Model',
            sections: [
              ConfigSection(
                heading: 'Model',
                addresses: [keys.provider.maxAgents.global],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(cubit.close);
    cubit
      ..activateProvider()
      ..activateProvider()
      ..activateProvider()
      ..confirmEdit('https://draft.test/v1')
      ..changePage(1);

    expect(cubit.providerState, isA<DiscardChangesState>());
    expect(cubit.state.data.selectedPageId, 'providers');

    cubit
      ..moveSelection(1)
      ..activateProvider();
    expect(cubit.state.data.selectedPageId, 'model');
    expect(cubit.providerState.data.dirty, isFalse);
    expect(
      cubit.providerState.data.draft,
      OpenAiEndpointPreset.custom.draft,
    );
  });

  test('handoff close commits ordinary config without saving a draft', () {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: _providersLayout,
    );
    addTearDown(cubit.close);

    cubit
      ..activateProvider()
      ..activateProvider()
      ..activateProvider()
      ..confirmEdit('https://draft.test/v1')
      ..closeSession();

    expect(cubit.providerState.data.draft, isNotNull);
    verify(useCase.endSession).called(1);
    verifyNever(useCase.cancelSession);
  });

  test('draft discard returns to roster without ending config', () {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: _providersLayout,
    );
    addTearDown(cubit.close);

    var closes = 0;
    cubit.onCloseRequested = () => closes++;
    cubit
      ..activateProvider()
      ..activateProvider()
      ..activateProvider()
      ..confirmEdit('https://draft.test/v1')
      ..requestClose();

    expect(cubit.providerState, isA<DiscardChangesState>());
    cubit
      ..moveSelection(1)
      ..activateProvider();
    expect(closes, 0);
    expect(cubit.providerState, isA<ProviderRosterState>());
    cubit.closeSession();

    verify(useCase.endSession).called(1);
    verifyNever(useCase.cancelSession);
  });

  test(
    'changing page while editing returns to browsing on the new page',
    () async {
      final cubit = _buildCubit(
        useCase: useCase,
        layout: layout,
      );
      addTearDown(cubit.close);

      cubit.openSession(toolCount: 0);
      await Future<void>.delayed(Duration.zero);

      // App -> Agent, then begin editing the multi-line system prompt.
      cubit.changePage(1);
      cubit.beginEdit();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state, isA<EditingState>());
      final editingPage = cubit.state.data.selectedPageId;

      // Tab while editing advances the page and drops back to browsing,
      // with the selection reset to the top of the new page.
      cubit.changePage(1);
      await Future<void>.delayed(Duration.zero);

      expect(cubit.state, isA<BrowsingState>());
      expect(cubit.state.data.selectedPageId, isNot(editingPage));
      expect(cubit.state.selectedIndex, 0);

      cubit.closeSession();
    },
  );

  ConfigLayout navigationLayout() => const ConfigLayout(
    initialPageId: 'providers',
    pages: [
      ConfigDocumentPage(id: 'before', label: 'Before'),
      ConfigProvidersPage(id: 'providers', label: 'Providers'),
      ConfigDocumentPage(id: 'after', label: 'After'),
      ConfigDocumentPage(id: 'last', label: 'Last'),
    ],
  );

  test('provider navigation preserves backward and multi-page requests', () {
    for (final delta in [-1, 2]) {
      final cubit = _buildCubit(useCase: useCase, layout: navigationLayout());
      addTearDown(cubit.close);

      cubit.changePage(delta);

      expect(cubit.state.data.selectedPageId, delta == -1 ? 'before' : 'last');
    }
  });

  test('discard resumes the original backward page request', () {
    final cubit = _buildCubit(useCase: useCase, layout: navigationLayout());
    addTearDown(cubit.close);
    cubit
      ..openSession(toolCount: 0)
      ..activateProvider()
      ..activateProvider()
      ..activateProvider()
      ..confirmEdit('https://draft.test/v1')
      ..changePage(-1);

    expect(cubit.providerState, isA<DiscardChangesState>());
    expect(cubit.state.data.selectedPageId, 'providers');
    cubit
      ..moveSelection(1)
      ..activateProvider()
      ..closeSession();

    expect(cubit.state.data.selectedPageId, 'before');
    verify(useCase.endSession).called(1);
    verifyNever(useCase.cancelSession);
  });

  test('saving resumes the original multi-page request', () {
    final providers = mockProviders();
    when(
      () => providers.saveEndpoint(
        preset: OpenAiEndpointPreset.custom,
        draft: const OpenAiEndpointDraft(baseUrl: 'https://draft.test/v1'),
      ),
    ).thenReturn(const EndpointSaved('draft'));
    final cubit = _buildCubit(
      useCase: useCase,
      layout: navigationLayout(),
      providers: providers,
    );
    addTearDown(cubit.close);
    cubit
      ..activateProvider()
      ..activateProvider()
      ..activateProvider()
      ..confirmEdit('https://draft.test/v1')
      ..changePage(2)
      ..activateProvider();

    expect(cubit.state.data.selectedPageId, 'last');
    expect(cubit.providerState.dirty, isFalse);
  });

  test('provider actions on ordinary config pages leave its editor alone', () {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.activateProvider();

    expect(cubit.providerState, isA<ProviderRosterState>());
    expect(cubit.providerState.data.draft, isNull);
  });
}
