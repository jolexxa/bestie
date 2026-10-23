// Tests are clearer with explicit `repo.x; repo.y;` than cascades.
// ignore_for_file: cascade_invocations

import 'package:bestie_built_in_server_use_case/bestie_built_in_server_use_case.dart';
import 'package:bestie_config_use_case/bestie_config_use_case.dart';
import 'package:bestie_config_view/src/schema/bestie_config_keys.dart';
import 'package:bestie_config_view/src/schema/config_schema.dart';
import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:bestie_config_view/src/state/config_logic.dart';
import 'package:bestie_config_view/src/state/info_layout.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../config_stub.dart';

const _defaultPrompt = 'test prompt';

ConfigCubit _buildCubit({
  required ConfigUseCase useCase,
  required ConfigLayout layout,
  int toolCount = 0,
}) => ConfigCubit(configUseCase: useCase, layout: layout, toolCount: toolCount);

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

    // App -> Agent -> Provider. Sampling temperature sits below the model
    // folders, the provider rows and max agents.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(9);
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

    // App -> Agent -> Provider. Max agents follows the model folders and
    // the provider rows.
    cubit.changePage(1);
    cubit.changePage(1);
    cubit.moveSelection(8);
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
      'Custom endpoint',
      'OpenRouter',
      'Fireworks AI',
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
}
