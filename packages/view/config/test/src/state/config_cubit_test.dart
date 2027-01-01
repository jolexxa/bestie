// Tests are clearer with explicit `repo.x; repo.y;` than cascades.
// ignore_for_file: cascade_invocations

import 'package:bestie_config_view/src/schema/bestie_config_keys.dart';
import 'package:bestie_config_view/src/schema/config_schema.dart';
import 'package:bestie_config_view/src/state/collection_logic.dart';
import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:bestie_config_view/src/state/config_logic.dart';
import 'package:bestie_config_view/src/state/info_layout.dart';
import 'package:built_in_server_use_case/built_in_server_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider_protocol/provider_protocol.dart';
import 'package:provider_use_case/provider_use_case.dart';
import 'package:rxdart/rxdart.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

import '../config_stub.dart';

class _Editor extends Mock implements ConfigCollectionEditor {}

const _defaultPrompt = 'test prompt';

final _providersLayout = ConfigLayout(
  initialPageId: 'providers',
  pages: [providersPage],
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
  ValueStream<ToolDefinitions>? availableTools,
  ProviderUseCase? providers,
  CommandOpenResult Function(CommandOpenRequest request)? onCommandRequested,
}) {
  when(() => useCase.readMap(any())).thenReturn(const {});
  final mcp = _Editor();
  when(() => mcp.roster).thenReturn(const ProviderConfigSnapshot([]));
  when(() => mcp.rosterStream).thenAnswer((_) => const Stream.empty());
  return ConfigCubit(
    configUseCase: useCase,
    layout: layout,
    editors: {
      'mcp.servers': mcp,
      accounts.id: providers ?? mockProviders(),
    },
    availableTools: availableTools ?? toolUpdates(),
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

  test('reflects tools while closed and releases the subscription', () async {
    final updates = toolUpdates();
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
      availableTools: updates.stream,
    );
    expect(cubit.state.data.tools, isEmpty);
    updates.add(ToolDefinitions(const [imageTool]));
    await pumpEventQueue();
    cubit.openSession();
    expect(cubit.state.data.tools, [imageTool]);
    verify(useCase.beginSession).called(1);

    cubit.closeSession();
    verify(useCase.endSession).called(1);
    await cubit.close();
    expect(updates.hasListener, isFalse);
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

    cubit.openSession();
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.data.selectedPageId, after);
    cubit.closeSession();
  });

  test('document pages disable selection; info sizes to its rows', () async {
    final updates = toolUpdates(const [imageTool]);
    final cubit = _buildCubit(
      useCase: useCase,
      layout: layout,
      availableTools: updates.stream,
    );
    expect(cubit.state.data.tools, [imageTool]);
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
    final last = infoSelectableCount(toolCount: 1) - 1;
    expect(cubit.state.selectionMax, last);
    cubit.moveSelection(last);
    final moved = <int>[];
    cubit.onCursorMoved = moved.add;
    updates.add(ToolDefinitions());
    await pumpEventQueue();
    expect(cubit.state.data.tools, isEmpty);
    expect(cubit.state.selectionMax, last - 1);
    expect(cubit.state.selectedIndex, last - 1);
    expect(moved, [last - 1]);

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

    cubit.openSession();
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

  test('sound effects can be saved and reset independently of voice', () {
    final session = SessionConfigStub();
    addTearDown(session.dispose);
    final cubit = _buildCubit(useCase: session.useCase, layout: layout);
    addTearDown(cubit.close);
    final sounds = keys.app.soundEffects;
    final voice = keys.chat.voice;
    final page = layout.pageById('app')! as ConfigParamPage;

    cubit
      ..openSession()
      ..moveSelection(page.sections.first.addresses.indexOf(sounds.global));
    expect(cubit.state.selectedAddress, sounds.global);

    cubit.adjustValue(-1);
    expect(cubit.resolver.resolveBase(sounds.global), isFalse);
    expect(session.store.user.read(sounds.path), isNull);
    cubit.closeSession();
    expect(session.store.user.read(['app', 'soundEffects']), isFalse);

    cubit
      ..openSession()
      ..resetParam();
    expect(cubit.resolver.resolveBase(sounds.global), isTrue);
    cubit.closeSession();
    expect(session.store.user.read(sounds.path), isNull);
    expect(session.store.user.read(voice.path), isNull);
  });

  test('provider sampling writes through the config use case', () async {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.openSession();
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. Sampling follows the fixed provider settings.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(5);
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

    cubit.openSession();
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. Max agents follows the fixed provider keys.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(4);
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

    cubit.openSession();
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. The cap follows the Hub token.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(2);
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

    cubit.openSession();
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. The KV cache type follows the cap.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(3);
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
    'the app page separates speech and terminal settings',
    () {
      final page = layout.pageById('app')! as ConfigParamPage;

      expect(page.sections.map((section) => section.heading), [
        'App',
        'Speech',
        'Terminal',
      ]);
      expect(page.sections[1].addresses, [
        keys.chat.voice.global,
        keys.chat.speechSpeed.global,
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

    cubit.openSession();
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

    cubit.openSession();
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

    cubit.openSession();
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

    cubit.openSession();
    await Future<void>.delayed(Duration.zero);

    // App -> Agent -> Provider. The cap follows the Hub token.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(2);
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

    cubit.openSession();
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

    cubit.openSession();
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

    cubit.openSession();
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
        ..activateCollection()
        ..moveSelection(1)
        ..activateCollection();
      await Future<void>.delayed(Duration.zero);

      expect(requests.single.commandId, 'provider.select_model');
      expect(
        (requests.single.launchContext as ModelPickerLaunchContext?)
            ?.providerId,
        'openrouter',
      );
      expect(cubit.collectionState!.data.actionError, 'turn in progress');
      expect(cubit.collectionState, isA<CollectionDetailsState>());
    },
  );

  test('dirty page change asks before leaving and discard advances', () {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: ConfigLayout(
        initialPageId: 'providers',
        pages: [
          providersPage,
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
      ..activateCollection()
      ..activateCollection()
      ..activateCollection()
      ..confirmEdit('https://draft.test/v1')
      ..changePage(1);

    expect(cubit.collectionState, isA<CollectionDiscardState>());
    expect(cubit.state.data.selectedPageId, 'providers');

    cubit
      ..moveSelection(1)
      ..activateCollection();
    expect(cubit.state.data.selectedPageId, 'model');
    expect(cubit.collectionState, isNull);
    cubit.changePage(-1);
    expect(cubit.collectionState!.data.draft, isNull);
  });

  test('handoff close commits ordinary config without saving a draft', () {
    final cubit = _buildCubit(
      useCase: useCase,
      layout: _providersLayout,
    );
    addTearDown(cubit.close);

    cubit
      ..activateCollection()
      ..activateCollection()
      ..activateCollection()
      ..confirmEdit('https://draft.test/v1')
      ..closeSession();

    expect(cubit.collectionState!.data.draft, isNotNull);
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
      ..activateCollection()
      ..activateCollection()
      ..activateCollection()
      ..confirmEdit('https://draft.test/v1')
      ..requestClose();

    expect(cubit.collectionState, isA<CollectionDiscardState>());
    cubit
      ..moveSelection(1)
      ..activateCollection();
    expect(closes, 0);
    expect(cubit.collectionState, isA<CollectionRosterState>());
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

      cubit.openSession();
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

  ConfigLayout navigationLayout() => ConfigLayout(
    initialPageId: 'providers',
    pages: [
      const ConfigDocumentPage(id: 'before', label: 'Before'),
      providersPage,
      const ConfigDocumentPage(id: 'after', label: 'After'),
      const ConfigDocumentPage(id: 'last', label: 'Last'),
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
      ..openSession()
      ..activateCollection()
      ..activateCollection()
      ..activateCollection()
      ..confirmEdit('https://draft.test/v1')
      ..changePage(-1);

    expect(cubit.collectionState, isA<CollectionDiscardState>());
    expect(cubit.state.data.selectedPageId, 'providers');
    cubit
      ..moveSelection(1)
      ..activateCollection()
      ..closeSession();

    expect(cubit.state.data.selectedPageId, 'before');
    verify(useCase.endSession).called(1);
    verifyNever(useCase.cancelSession);
  });

  test('saving resumes the original multi-page request', () {
    final providers = mockProviders();
    when(
      () => providers.saveDraft(any()),
    ).thenReturn(const ConfigEntrySaved('draft'));
    final cubit = _buildCubit(
      useCase: useCase,
      layout: navigationLayout(),
      providers: providers,
    );
    addTearDown(cubit.close);
    cubit
      ..activateCollection()
      ..activateCollection()
      ..activateCollection()
      ..confirmEdit('https://draft.test/v1')
      ..changePage(2)
      ..activateCollection();

    expect(cubit.state.data.selectedPageId, 'last');
    expect(cubit.collectionState, isNull);
  });

  test('provider actions on ordinary config pages leave its editor alone', () {
    final cubit = _buildCubit(useCase: useCase, layout: layout);
    addTearDown(cubit.close);

    cubit.activateCollection();

    expect(cubit.collectionState, isNull);
  });
}
